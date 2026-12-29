// What shows the video inside the player's window (player.cpp): WebView2 (view_webview2.cpp), or a plain coloured box for
// trying the rest without it (view_box.cpp).
#pragma once
#include <windows.h>

#include <string>

struct Job {
	HWND window = nullptr; // the window to show it in
	std::wstring video; // eleven letters, checked
	std::wstring folder; // for the browser's files, emptied afterwards
	bool muted = false; // no sound at all, whatever is pressed in the player
	bool quiet = false; // starts without sound; YouTube's own button turns it on
	bool again = false; // the browser part has just gone down at the start
};

// In player.cpp.
void say(const char *line); // a line for the launcher
void give_up(const std::string &why); // says "failed <why>" and ends the program
void full_screen(bool on); // the video wants the whole screen, or no longer

// In the view. All on the program's one thread.
void view_start(const Job &job);
void view_place(HWND window); // fills this window from now on
void view_show(bool on); // off: hidden and paused
void view_moved(); // the launcher's window was moved
void view_leave_full_screen();
void view_close();
bool view_closed(); // nothing of it runs any longer
void view_end(); // it took too long: ends it by force
