// Instead of the browser: a coloured box that says it plays. For trying the player's window, its place and its lines
// without WebView2 or the internet (build.bat box). Never shipped.
#include "view.h"

namespace {
HWND box = nullptr;
bool shown = true;

LRESULT CALLBACK on_message(HWND at, UINT message, WPARAM w, LPARAM l) {
	if (message == WM_PAINT) {
		PAINTSTRUCT p;
		const HDC dc = BeginPaint(at, &p);
		RECT r;
		GetClientRect(at, &r);
		const HBRUSH back = CreateSolidBrush(RGB(30, 70, 130)), edge = CreateSolidBrush(RGB(255, 200, 60));
		FillRect(dc, &r, back);
		FrameRect(dc, &r, edge); // one sharp pixel all round: a scaled picture would blur it
		SetTextColor(dc, RGB(255, 255, 255));
		SetBkMode(dc, TRANSPARENT);
		DrawTextW(dc, L"The video plays here (stand-in)", -1, &r, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
		DeleteObject(back);
		DeleteObject(edge);
		EndPaint(at, &p);
		return 0;
	}
	if (message == WM_LBUTTONDBLCLK) {
		full_screen(GetParent(at) == nullptr || (GetWindowLongPtrW(GetParent(at), GWL_STYLE) & WS_CHILD) != 0);
		return 0;
	}
	return DefWindowProcW(at, message, w, l);
}
} // namespace

void view_start(const Job &job) {
	WNDCLASSW kind = {};
	kind.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
	kind.lpfnWndProc = on_message;
	kind.hInstance = GetModuleHandleW(nullptr);
	kind.lpszClassName = L"ZenithLauncherPlayerBox";
	RegisterClassW(&kind);
	RECT r;
	GetClientRect(job.window, &r);
	box = CreateWindowExW(0, kind.lpszClassName, L"", WS_CHILD | WS_VISIBLE, 0, 0, r.right, r.bottom, job.window, nullptr, kind.hInstance, nullptr);
	say("ready");
	say("playing");
}

void view_place(HWND window) {
	RECT r;
	GetClientRect(window, &r);
	SetParent(box, window);
	SetWindowPos(box, HWND_TOP, 0, 0, r.right, r.bottom, SWP_NOACTIVATE);
}

void view_show(bool on) {
	if (on != shown) {
		shown = on;
		say(on ? "playing" : "paused");
	}
}

void view_moved() {}

void view_leave_full_screen() {
	full_screen(false);
}

void view_close() {}

bool view_closed() {
	return true;
}

void view_end() {}
