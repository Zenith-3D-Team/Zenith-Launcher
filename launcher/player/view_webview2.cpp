// The video in Microsoft's WebView2, which Windows 10 and 11 have. The browser part shows one page, made here, and in it
// YouTube's own embedded player from youtube-nocookie.com as YouTube gives it: nothing of it is changed, hidden or saved.
//
// YouTube asks an app to name itself in the Referer header, as "https://<the app's id>" (YouTube's Required Minimum
// Functionality, API Client Identity). So the page has that address. No request for it leaves the computer: this
// program answers it.

#include "view.h"

#include <objbase.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <tlhelp32.h>
#include <urlmon.h>
#include <wrl.h>

#include <WebView2.h>
#include <WebView2EnvironmentOptions.h>

#include <algorithm>
#include <iterator>
#include <string>
#include <vector>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

namespace {

constexpr wchar_t SITE[] = L"https://zenith-3d-team.zenith-launcher";
constexpr wchar_t PAGE[] = L"https://zenith-3d-team.zenith-launcher/player";

// The words the page may say; anything else is not heard.
const char *const WORDS[] = { "ready", "playing", "paused", "ended", "sound on", "sound off" };

constexpr wchar_t HEADERS[] = L"Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n"
							  L"Referrer-Policy: strict-origin-when-cross-origin\r\n"
							  L"Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline' https://www.youtube.com; "
							  L"style-src 'unsafe-inline'; frame-src https://www.youtube-nocookie.com; base-uri 'none'; form-action 'none'";

// @ stands for the video's id, $ for whether it starts by itself: without sound the script starts it, when it has turned the
// sound off. The script around the frame is YouTube's documented one (IFrame Player API).
constexpr char HTML[] = R"~(<!DOCTYPE html><html><head><meta charset="utf-8"><title>Zenith Launcher</title>
<style>html, body, iframe { margin: 0; border: 0; width: 100%; height: 100%; display: block; overflow: hidden; background: #000 }</style></head><body>
<iframe id="player" allow="autoplay; encrypted-media; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"
src="https://www.youtube-nocookie.com/embed/@?autoplay=$&amp;enablejsapi=1&amp;playsinline=1&amp;rel=0&amp;origin=https%3A%2F%2Fzenith-3d-team.zenith-launcher"></iframe>
<script>
const host = window.chrome.webview, tell = word => host.postMessage(word);
const quiet = $ === 0;
let player = null, there = false, playing = false, away = false, wait = false, sound = null;
function listen() {
	const now = !player.isMuted() && player.getVolume() > 0;
	if (now !== sound) { sound = now; tell(now ? "sound on" : "sound off"); }
}
function onYouTubeIframeAPIReady() {
	player = new YT.Player("player", { events: {
		onReady() {
			there = true;
			if (quiet) player.mute();
			tell("ready");
			setInterval(listen, 500);
			if (away) { wait = true; player.pauseVideo(); } else if (quiet) player.playVideo();
		},
		onStateChange(e) {
			playing = e.data === 1 || e.data === 3;
			const word = { 0: "ended", 1: "playing", 2: "paused" }[e.data];
			if (word) tell(word);
			if (e.data === 1 && away) { wait = true; player.pauseVideo(); }
		},
		onError(e) { tell("error " + Number(e.data)); },
	} });
}
host.addEventListener("message", e => {
	if (e.data === "leave") { if (document.fullscreenElement) document.exitFullscreen(); return; }
	away = e.data === "hide";
	if (!there) return;
	if (away && playing) { wait = true; player.pauseVideo(); }
	if (!away && wait) { wait = false; player.playVideo(); }
});
</script><script src="https://www.youtube.com/iframe_api" onerror="tell('error 0')"></script></body></html>)~";

Job job;
ComPtr<ICoreWebView2Environment> environment;
ComPtr<ICoreWebView2Controller> controller;
ComPtr<ICoreWebView2> view;
HWND now_in = nullptr;
bool shown = true;
bool making = false; // the browser is starting: have_view() comes, whatever happens
bool closed = false;
HRESULT wrong = S_OK; // the first call that failed

bool fine(HRESULT result) {
	if (FAILED(result) && SUCCEEDED(wrong)) {
		wrong = result;
	}
	return SUCCEEDED(result);
}

// Only what a WebView2 doesn't have yet makes it too old. Everything else can be a browser that went down as it started.
void give_up_start(HRESULT why) {
	give_up(why == E_NOINTERFACE || why == E_NOTIMPL ? "old-runtime" : "crashed at-start " + std::to_string(why));
}

ULONGLONG began(HANDLE process) {
	FILETIME start = {}, end, kernel, user;
	GetProcessTimes(process, &start, &end, &kernel, &user);
	return (static_cast<ULONGLONG>(start.dwHighDateTime) << 32) | start.dwLowDateTime;
}

// The browsers that this program started and that still run, whichever of them WebView2 talks to. To be closed.
std::vector<HANDLE> browsers() {
	std::vector<HANDLE> out;
	const HANDLE all = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
	if (all == INVALID_HANDLE_VALUE) {
		return out;
	}
	PROCESSENTRY32W one = { sizeof(one) };
	for (BOOL more = Process32FirstW(all, &one); more; more = Process32NextW(all, &one)) {
		if (one.th32ParentProcessID != GetCurrentProcessId() || _wcsicmp(one.szExeFile, L"msedgewebview2.exe") != 0) {
			continue;
		}
		const HANDLE process = OpenProcess(SYNCHRONIZE | PROCESS_TERMINATE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, one.th32ProcessID);
		if (process == nullptr) {
			continue;
		}
		// An older one is the child of another program that had this one's number.
		if (began(process) >= began(GetCurrentProcess()) && WaitForSingleObject(process, 0) == WAIT_TIMEOUT) {
			out.push_back(process);
		} else {
			CloseHandle(process);
		}
	}
	CloseHandle(all);
	return out;
}

struct Text { // a string of WebView2's, freed
	LPWSTR text = nullptr;
	~Text() { CoTaskMemFree(text); }
	std::wstring get() const { return text != nullptr ? text : L""; }
};

// Opens a page of YouTube in the player's own browser; no other address.
void open_outside(const std::wstring &address) {
	ComPtr<IUri> uri;
	if (address.size() > 2000 || FAILED(CreateUri(address.c_str(), Uri_CREATE_CANONICALIZE | Uri_CREATE_NO_DECODE_EXTRA_INFO, 0, &uri))) {
		return;
	}
	BSTR host = nullptr, whole = nullptr;
	DWORD scheme = 0, port = 0;
	uri->GetScheme(&scheme);
	uri->GetPort(&port);
	uri->GetHost(&host);
	uri->GetAbsoluteUri(&whole);
	const std::wstring name = host != nullptr ? host : L"";
	const wchar_t *const ours[] = { L"youtube.com", L"www.youtube.com", L"m.youtube.com", L"youtu.be", L"www.youtube-nocookie.com" };
	if (whole != nullptr && scheme == URL_SCHEME_HTTPS && port == 443 && std::find(std::begin(ours), std::end(ours), name) != std::end(ours)) {
		ShellExecuteW(nullptr, L"open", whole, nullptr, nullptr, SW_SHOWNORMAL);
	}
	SysFreeString(host);
	SysFreeString(whole);
}

void fill() {
	RECT r;
	if (controller != nullptr && GetClientRect(now_in, &r)) {
		controller->put_Bounds(r);
	}
}

// Everything the video doesn't need is off. False when a protection can't be set: then nothing is shown.
bool lock_down() {
	ComPtr<ICoreWebView2Settings> s;
	if (!fine(view->get_Settings(&s))) {
		return false;
	}
	bool ok = fine(s->put_AreDevToolsEnabled(FALSE)) && fine(s->put_AreDefaultContextMenusEnabled(FALSE)) &&
			fine(s->put_AreHostObjectsAllowed(FALSE)) && fine(s->put_AreDefaultScriptDialogsEnabled(FALSE)) &&
			fine(s->put_IsStatusBarEnabled(FALSE)) && fine(s->put_IsZoomControlEnabled(FALSE)) &&
			fine(s->put_IsBuiltInErrorPageEnabled(FALSE));
	ComPtr<ICoreWebView2Settings3> keys;
	ok = ok && fine(s.As(&keys)) && fine(keys->put_AreBrowserAcceleratorKeysEnabled(FALSE));
	ComPtr<ICoreWebView2Settings4> forms;
	ok = ok && fine(s.As(&forms)) && fine(forms->put_IsPasswordAutosaveEnabled(FALSE)) &&
			fine(forms->put_IsGeneralAutofillEnabled(FALSE));
	return ok;
}

bool refuse_the_rest() {
	EventRegistrationToken t;
	bool ok = fine(view->add_NavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *e) -> HRESULT {
				Text to;
				e->get_Uri(&to.text);
				if (to.get() != PAGE) {
					e->put_Cancel(TRUE);
				}
				return S_OK;
			}).Get(), &t));
	ok = ok && fine(view->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2NewWindowRequestedEventArgs *e) -> HRESULT {
				e->put_Handled(TRUE);
				BOOL pressed = FALSE;
				Text to;
				e->get_IsUserInitiated(&pressed);
				e->get_Uri(&to.text);
				if (pressed) {
					open_outside(to.get());
				}
				return S_OK;
			}).Get(), &t));
	ok = ok && fine(view->add_PermissionRequested(Callback<ICoreWebView2PermissionRequestedEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2PermissionRequestedEventArgs *e) -> HRESULT {
				COREWEBVIEW2_PERMISSION_KIND kind = COREWEBVIEW2_PERMISSION_KIND_UNKNOWN_PERMISSION;
				e->get_PermissionKind(&kind);
				e->put_State(kind == COREWEBVIEW2_PERMISSION_KIND_AUTOPLAY ? COREWEBVIEW2_PERMISSION_STATE_ALLOW : COREWEBVIEW2_PERMISSION_STATE_DENY);
				return S_OK;
			}).Get(), &t));
	ComPtr<ICoreWebView2_4> downloads;
	ok = ok && fine(view.As(&downloads)) && fine(downloads->add_DownloadStarting(Callback<ICoreWebView2DownloadStartingEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2DownloadStartingEventArgs *e) -> HRESULT {
				e->put_Handled(TRUE);
				return e->put_Cancel(TRUE);
			}).Get(), &t));
	ComPtr<ICoreWebView2_10> passwords;
	ok = ok && fine(view.As(&passwords)) && fine(passwords->add_BasicAuthenticationRequested(Callback<ICoreWebView2BasicAuthenticationRequestedEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2BasicAuthenticationRequestedEventArgs *e) -> HRESULT { return e->put_Cancel(TRUE); }).Get(), &t));
	ComPtr<ICoreWebView2_18> programs;
	ok = ok && fine(view.As(&programs)) && fine(programs->add_LaunchingExternalUriScheme(Callback<ICoreWebView2LaunchingExternalUriSchemeEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2LaunchingExternalUriSchemeEventArgs *e) -> HRESULT { return e->put_Cancel(TRUE); }).Get(), &t));
	return ok;
}

std::string page() {
	std::string text(HTML);
	std::string id;
	for (const wchar_t c : job.video) {
		id += static_cast<char>(c); // checked: letters, digits, - and _
	}
	for (size_t at; (at = text.find('$')) != std::string::npos;) {
		text[at] = job.quiet ? '0' : '1';
	}
	return text.replace(text.find('@'), 1, id);
}

bool answer_the_page() {
	EventRegistrationToken t;
	return fine(view->AddWebResourceRequestedFilter((std::wstring(SITE) + L"/*").c_str(), COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL)) &&
			fine(view->add_WebResourceRequested(Callback<ICoreWebView2WebResourceRequestedEventHandler>(
					[](ICoreWebView2 *, ICoreWebView2WebResourceRequestedEventArgs *e) -> HRESULT {
						ComPtr<ICoreWebView2WebResourceRequest> asked;
						Text what;
						e->get_Request(&asked);
						if (asked != nullptr) {
							asked->get_Uri(&what.text);
						}
						const bool ours = what.get() == PAGE;
						const std::string text = ours ? page() : "";
						ComPtr<IStream> body;
						body.Attach(SHCreateMemStream(reinterpret_cast<const BYTE *>(text.data()), static_cast<UINT>(text.size())));
						ComPtr<ICoreWebView2WebResourceResponse> answer;
						environment->CreateWebResourceResponse(body.Get(), ours ? 200 : 404, ours ? L"OK" : L"Not Found", ours ? HEADERS : L"", &answer);
						return e->put_Response(answer.Get());
					}).Get(), &t));
}

bool listen() {
	EventRegistrationToken t;
	bool ok = fine(view->add_WebMessageReceived(Callback<ICoreWebView2WebMessageReceivedEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *e) -> HRESULT {
				Text from, words;
				e->get_Source(&from.text);
				if (from.get() != PAGE || FAILED(e->TryGetWebMessageAsString(&words.text))) {
					return S_OK;
				}
				const std::wstring word = words.get();
				for (const char *known : WORDS) {
					if (word == std::wstring(known, known + strlen(known))) {
						say(known);
					}
				}
				if (word.rfind(L"error ", 0) == 0) {
					const int code = _wtoi(word.c_str() + 6);
					give_up(code == 0 ? "network" : "video " + std::to_string(code));
				}
				return S_OK;
			}).Get(), &t));
	ok = ok && fine(view->add_NavigationCompleted(Callback<ICoreWebView2NavigationCompletedEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2NavigationCompletedEventArgs *e) -> HRESULT {
				BOOL good = FALSE;
				UINT64 which = 0;
				static UINT64 page_is = 0; // a refused navigation completes too, without success
				e->get_IsSuccess(&good);
				e->get_NavigationId(&which);
				if (page_is == 0) {
					page_is = which;
					if (!good) {
						give_up("page");
					}
				}
				return S_OK;
			}).Get(), &t));
	ok = ok && fine(view->add_ProcessFailed(Callback<ICoreWebView2ProcessFailedEventHandler>(
			[](ICoreWebView2 *, ICoreWebView2ProcessFailedEventArgs *e) -> HRESULT {
				COREWEBVIEW2_PROCESS_FAILED_KIND kind = COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED;
				e->get_ProcessFailedKind(&kind);
				if (kind == COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED || kind == COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED ||
						kind == COREWEBVIEW2_PROCESS_FAILED_KIND_FRAME_RENDER_PROCESS_EXITED) {
					// The others start again by themselves. The two numbers are for the log: which one, and how it ended.
					INT32 code = 0;
					ComPtr<ICoreWebView2ProcessFailedEventArgs2> more;
					if (SUCCEEDED(e->QueryInterface(IID_PPV_ARGS(&more)))) {
						more->get_ExitCode(&code);
					}
					give_up("crashed " + std::to_string(static_cast<int>(kind)) + " " + std::to_string(code));
				}
				return S_OK;
			}).Get(), &t));
	ok = ok && fine(view->add_ContainsFullScreenElementChanged(Callback<ICoreWebView2ContainsFullScreenElementChangedEventHandler>(
			[](ICoreWebView2 *sender, IUnknown *) -> HRESULT {
				BOOL on = FALSE;
				sender->get_ContainsFullScreenElement(&on);
				full_screen(on != FALSE);
				return S_OK;
			}).Get(), &t));
	return ok;
}

HRESULT have_view(HRESULT result, ICoreWebView2Controller *made) {
	making = false;
	if (closed) {
		if (made != nullptr) {
			made->Close();
		}
		return S_OK;
	}
	if (!fine(result) || made == nullptr || !fine(made->get_CoreWebView2(&view))) {
		give_up_start(wrong);
		return S_OK;
	}
	controller = made;
	ComPtr<ICoreWebView2Controller2> look;
	if (SUCCEEDED(controller.As(&look))) {
		look->put_DefaultBackgroundColor({ 255, 0, 0, 0 });
	}
	ComPtr<ICoreWebView2_8> sound;
	if (job.muted && (!fine(view.As(&sound)) || !fine(sound->put_IsMuted(TRUE)))) {
		give_up_start(wrong);
		return S_OK;
	}
	if (!lock_down() || !refuse_the_rest() || !answer_the_page() || !listen()) {
		give_up_start(wrong);
		return S_OK;
	}
	fill();
	controller->put_IsVisible(shown);
	if (!fine(view->Navigate(PAGE))) {
		give_up_start(wrong);
	}
	return S_OK;
}

HRESULT have_environment(HRESULT result, ICoreWebView2Environment *made) {
	making = false; // no browser is there yet
	if (closed) {
		return S_OK;
	}
	if (!fine(result) || made == nullptr) {
		give_up_start(wrong);
		return S_OK;
	}
	environment = made;
	ComPtr<ICoreWebView2Environment10> newer;
	ComPtr<ICoreWebView2ControllerOptions> options;
	if (!fine(environment.As(&newer)) || !fine(newer->CreateCoreWebView2ControllerOptions(&options)) ||
			!fine(options->put_IsInPrivateModeEnabled(TRUE))) {
		give_up_start(wrong);
		return S_OK;
	}
	making = true;
	if (!fine(newer->CreateCoreWebView2ControllerWithOptions(job.window, options.Get(),
				Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(have_view).Get()))) {
		making = false;
		give_up_start(wrong);
	}
	return S_OK;
}

} // namespace

void view_start(const Job &given) {
	job = given;
	now_in = job.window;
	Text version;
	if (FAILED(GetAvailableCoreWebView2BrowserVersionString(nullptr, &version.text)) || version.text == nullptr) {
		give_up("no-runtime");
		return;
	}
	auto options = Microsoft::WRL::Make<CoreWebView2EnvironmentOptions>();
	// The player pressed play in the launcher, which the browser part can't know. It needs no new parts of its own from
	// Microsoft: they would go into the folder that is emptied after every video. And nobody is asked where our page's
	// address is: there is no such place, and this program answers for it.
	std::wstring how = L"--autoplay-policy=no-user-gesture-required --disable-component-update "
			L"--host-resolver-rules=\"MAP zenith-3d-team.zenith-launcher ~NOTFOUND\"";
	// Two seconds after its start the browser part looks once which protected films this computer could show, and loads
	// Windows' HEVC decoder for it. RivaTuner's overlay can crash it then. That look is a background task; without those it
	// doesn't happen. They are missing in many other places, so only after such a crash.
	if (job.again) {
		how += L" --disable-best-effort-tasks";
	}
	options->put_AdditionalBrowserArguments(how.c_str());
	ComPtr<ICoreWebView2EnvironmentOptions3> crashes;
	if (SUCCEEDED(options.As(&crashes))) {
		crashes->put_IsCustomCrashReportingEnabled(TRUE); // reports of a crash stay in the folder that is emptied
	}
	making = true;
	const HRESULT made = CreateCoreWebView2EnvironmentWithOptions(nullptr, job.folder.c_str(), options.Get(),
			Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(have_environment).Get());
	if (FAILED(made)) {
		making = false;
		if (made == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND)) {
			give_up("no-runtime");
		} else {
			give_up_start(made);
		}
	}
}

void view_place(HWND window) {
	if (controller != nullptr && window != now_in) {
		controller->put_ParentWindow(window);
	}
	now_in = window;
	fill();
}

void view_show(bool on) {
	shown = on;
	if (controller != nullptr) {
		controller->put_IsVisible(on);
		view->PostWebMessageAsString(on ? L"show" : L"hide");
	}
}

void view_moved() {
	if (controller != nullptr) {
		controller->NotifyParentWindowPositionChanged();
	}
}

void view_leave_full_screen() {
	if (view != nullptr) {
		view->PostWebMessageAsString(L"leave");
	}
}

void view_close() {
	closed = true;
	if (controller != nullptr) {
		controller->Close();
	} // else have_view() closes it, when it comes
	view.Reset();
	controller.Reset();
}

bool view_closed() {
	const std::vector<HANDLE> left = browsers();
	for (const HANDLE one : left) {
		CloseHandle(one);
	}
	return left.empty() && !making;
}

void view_end() {
	for (const HANDLE one : browsers()) {
		TerminateProcess(one, 1);
		CloseHandle(one);
	}
}
