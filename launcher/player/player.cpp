// Zenith Launcher's video player: a small program the launcher starts when a video's picture is pressed
// (app/scripts/core/video_player.gd). It puts a window of its own into the launcher's, over the picture, and shows
// YouTube's own embedded player in it (view_webview2.cpp).
//
//   Zenith-Launcher-Player.exe --window=<the launcher's> --video=<id> --cache=<folder> --place=x,y,w,h [--quiet] [--again] [--muted]
//
// Reads lines:  place x y w h (pixels in the launcher's window), hide, show, stop
// Writes lines: ready, playing, paused, ended, sound on, sound off, full on, full off, failed <why>
//
// It ends with "stop", when its input closes or when the launcher's window is gone.

#include "view.h"

#include <objbase.h>
#include <shellapi.h>

#include <cstdio>
#include <atomic>
#include <filesystem>
#include <memory>
#include <thread>

namespace {

constexpr UINT LINE = WM_APP + 1; // lParam: a std::string to delete
constexpr UINT INPUT_CLOSED = WM_APP + 2;
constexpr UINT_PTR LOOK = 1;
constexpr DWORD LONGEST_END = 10000; // ms until this program just goes when it can't stop the video
constexpr DWORD LONGEST_CLEAN = 30000; // ms for the browser to go, and again for its folder: a busy computer needs them
constexpr DWORD BROWSER_END = 3000; // ms the browser gets to end by itself
constexpr size_t LONGEST_LINE = 200;
constexpr wchar_t CLASS_NAME[] = L"ZenithLauncherPlayer";

HWND launcher = nullptr;
HWND window = nullptr; // in the launcher's
HWND full = nullptr; // over the whole screen, while the video asks for that
RECT place = {};
POINT launcher_at = {};
bool wanted = true; // what the launcher last said: show or hide
bool leaving = false;
std::atomic<bool> silent = false; // nothing plays any more

// Ends this program when it takes too long to end. A browser that hangs doesn't keep it: nobody would see it, and it would go
// on playing.
void end_after(DWORD ms) {
	Sleep(ms);
	if (silent) {
		Sleep(LONGEST_CLEAN * 2);
	}
	TerminateProcess(GetCurrentProcess(), 1);
}

void leave() {
	if (leaving) {
		return;
	}
	leaving = true;
	std::thread(end_after, LONGEST_END).detach();
	if (IsWindow(full)) {
		ShowWindow(full, SW_HIDE);
	}
	if (IsWindow(window)) {
		if (GetFocus() != nullptr) {
			SetFocus(launcher);
		}
		ShowWindow(window, SW_HIDE);
	}
	PostQuitMessage(0);
}

void put() {
	SetWindowPos(window, HWND_TOP, place.left, place.top, place.right - place.left, place.bottom - place.top, SWP_NOACTIVATE);
}

void obey(const std::string &line) {
	int x, y, w, h;
	if (sscanf_s(line.c_str(), "place %d %d %d %d", &x, &y, &w, &h) == 4 && w > 0 && h > 0 && w < 32000 && h < 32000) {
		place = { x, y, x + w, y + h };
		put();
	} else if (line == "show" || line == "hide") {
		wanted = line == "show";
		if (full == nullptr) {
			ShowWindow(window, wanted ? SW_SHOWNOACTIVATE : SW_HIDE);
			view_show(wanted);
		}
	} else if (line == "stop") {
		leave();
	}
}

LRESULT CALLBACK on_message(HWND at, UINT message, WPARAM w, LPARAM l) {
	switch (message) {
		case LINE: {
			std::unique_ptr<std::string> line(reinterpret_cast<std::string *>(l));
			if (!leaving) {
				obey(*line);
			}
			return 0;
		}
		case INPUT_CLOSED:
			leave();
			return 0;
		case WM_SIZE:
			if (at == (full != nullptr ? full : window)) {
				view_place(at);
			}
			return 0;
		case WM_TIMER: {
			RECT now;
			if (!GetWindowRect(launcher, &now)) {
				leave();
			} else if (now.left != launcher_at.x || now.top != launcher_at.y) {
				launcher_at = { now.left, now.top };
				view_moved();
			}
			return 0;
		}
		case WM_CLOSE: // Alt+F4 over the whole screen
			view_leave_full_screen();
			return 0;
		case WM_DESTROY:
			if (at == window) { // with the launcher's window
				leave();
			}
			return 0;
	}
	return DefWindowProcW(at, message, w, l);
}

void read_lines() {
	const HANDLE in = GetStdHandle(STD_INPUT_HANDLE);
	std::string line;
	char c;
	DWORD got = 0;
	while (ReadFile(in, &c, 1, &got, nullptr) && got == 1) {
		if (c == '\n') {
			auto *whole = new std::string(line);
			if (!PostMessageW(window, LINE, 0, reinterpret_cast<LPARAM>(whole))) {
				delete whole;
			}
			line.clear();
		} else if (c != '\r' && line.size() < LONGEST_LINE) {
			line += c;
		}
	}
	PostMessageW(window, INPUT_CLOSED, 0, 0);
	end_after(LONGEST_END * 2); // for a window that no longer answers; the program is over long before this
}

bool is_video(const std::wstring &id) {
	return id.size() == 11 && id.find_first_not_of(L"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-") == std::wstring::npos;
}

// Every run has a folder of its own, named by its process: another launcher may be playing something too.
void empty_folders(const std::filesystem::path &all) {
	std::error_code e;
	// Not a range loop: its step to the next one throws when the folder goes away meanwhile.
	for (std::filesystem::directory_iterator it(all, e), end; !e && it != end; it.increment(e)) {
		const std::filesystem::path one = it->path();
		const std::wstring name = one.filename().wstring();
		if (name.empty() || name.size() > 10 || name.find_first_not_of(L"0123456789") != std::wstring::npos) {
			continue;
		}
		const DWORD id = wcstoul(name.c_str(), nullptr, 10);
		const HANDLE other = id != GetCurrentProcessId() ? OpenProcess(SYNCHRONIZE, FALSE, id) : nullptr;
		const bool runs = other != nullptr && WaitForSingleObject(other, 0) == WAIT_TIMEOUT;
		if (other != nullptr) {
			CloseHandle(other);
		}
		if (!runs) {
			std::error_code ignored;
			std::filesystem::remove_all(one, ignored);
		}
	}
	std::filesystem::remove(all, e); // only when it is empty
}

// Waits a moment; what WebView2 still has to say comes as a message.
void wait_a_moment(DWORD ms) {
	MsgWaitForMultipleObjects(0, nullptr, FALSE, ms, QS_ALLINPUT);
	MSG m;
	while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) {
		DispatchMessageW(&m);
	}
}

// The browser's processes end after this one closes the view, and keep their files until then. One that is closed while it
// starts comes first, to be closed.
void wait_for_the_browser() {
	const ULONGLONG from = GetTickCount64();
	while (!view_closed() && GetTickCount64() < from + LONGEST_CLEAN) {
		if (GetTickCount64() > from + BROWSER_END) {
			view_end();
		}
		wait_a_moment(50);
	}
}

} // namespace

void say(const char *line) {
	const std::string whole = std::string(line) + "\n";
	DWORD sent = 0;
	WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), whole.data(), static_cast<DWORD>(whole.size()), &sent, nullptr);
}

void give_up(const std::string &why) {
	if (!leaving) {
		say(("failed " + why).c_str());
		leave();
	}
}

void full_screen(bool on) {
	if (leaving || on == (full != nullptr)) {
		return;
	}
	if (on) {
		MONITORINFO screen = { sizeof(screen) };
		GetMonitorInfoW(MonitorFromWindow(launcher, MONITOR_DEFAULTTONEAREST), &screen);
		const RECT &r = screen.rcMonitor;
		full = CreateWindowExW(0, CLASS_NAME, L"Zenith Launcher", WS_POPUP | WS_CLIPCHILDREN, r.left, r.top, r.right - r.left, r.bottom - r.top,
				launcher, nullptr, GetModuleHandleW(nullptr), nullptr);
		if (full == nullptr) {
			return;
		}
		view_place(full);
		ShowWindow(full, SW_SHOW);
		SetForegroundWindow(full);
		ShowWindow(window, SW_HIDE);
	} else {
		const HWND was = full;
		full = nullptr;
		view_place(window);
		ShowWindow(window, wanted ? SW_SHOWNOACTIVATE : SW_HIDE);
		view_show(wanted);
		DestroyWindow(was);
		SetForegroundWindow(launcher);
	}
	say(on ? "full on" : "full off");
}

int WINAPI wWinMain(HINSTANCE program, HINSTANCE, PWSTR, int) {
	std::wstring cache;
	Job job;
	int count = 0;
	wchar_t **words = CommandLineToArgvW(GetCommandLineW(), &count);
	for (int i = 1; words != nullptr && i < count; i++) {
		const std::wstring word = words[i];
		const size_t cut = word.find(L'=');
		const std::wstring name = word.substr(0, cut), value = cut == std::wstring::npos ? L"" : word.substr(cut + 1);
		if (name == L"--window") {
			launcher = reinterpret_cast<HWND>(static_cast<INT_PTR>(_wcstoi64(value.c_str(), nullptr, 10)));
		} else if (name == L"--video") {
			job.video = value;
		} else if (name == L"--cache") {
			cache = value;
		} else if (name == L"--muted") {
			job.muted = true;
		} else if (name == L"--quiet") {
			job.quiet = true;
		} else if (name == L"--again") {
			job.again = true;
		} else if (name == L"--place") {
			int x, y, w, h;
			if (swscanf_s(value.c_str(), L"%d,%d,%d,%d", &x, &y, &w, &h) == 4) {
				place = { x, y, x + w, y + h };
			}
		}
	}
	LocalFree(words);
	const std::filesystem::path root(cache);
	if (!is_video(job.video) || !root.is_absolute() || !IsWindow(launcher)) {
		say("failed start");
		return 2;
	}
	// The launcher's own kind of scaling, so that its pixels are ours.
	SetProcessDpiAwarenessContext(GetWindowDpiAwarenessContext(launcher));
	CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);

	const std::filesystem::path all = root / L"youtube-player";
	empty_folders(all);
	job.folder = (all / std::to_wstring(GetCurrentProcessId())).wstring();
	std::error_code e;
	std::filesystem::create_directories(job.folder, e);

	WNDCLASSW kind = {};
	kind.lpfnWndProc = on_message;
	kind.hInstance = program;
	kind.lpszClassName = CLASS_NAME;
	kind.hCursor = LoadCursorW(nullptr, IDC_ARROW);
	kind.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
	RegisterClassW(&kind);
	window = CreateWindowExW(WS_EX_NOPARENTNOTIFY, CLASS_NAME, L"", WS_CHILD | WS_CLIPCHILDREN | WS_CLIPSIBLINGS, place.left, place.top,
			place.right - place.left, place.bottom - place.top, launcher, nullptr, program, nullptr);
	if (window == nullptr) {
		say("failed start");
		return 2;
	}
	std::thread(read_lines).detach();
	SetTimer(window, LOOK, 250, nullptr);
	put();
	ShowWindow(window, SW_SHOWNOACTIVATE);
	job.window = window;
	view_start(job);

	MSG m;
	while (GetMessageW(&m, nullptr, 0, 0) > 0) {
		TranslateMessage(&m);
		DispatchMessageW(&m);
	}
	view_close();
	silent = true;
	wait_for_the_browser();
	const ULONGLONG from = GetTickCount64();
	while (std::filesystem::exists(job.folder, e) && GetTickCount64() < from + LONGEST_CLEAN) {
		empty_folders(all);
		wait_a_moment(100);
	}
	ExitProcess(0); // the reading thread still waits for its next line
}
