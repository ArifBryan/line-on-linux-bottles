/* Hide LINE's drop-shadow windows, which Wine keeps above every other Linux app.
 *
 * Runs inside the bottle. Event-driven: it sleeps until a window is shown.
 * A shadow window is a thin (<= 16 px on one side) popup owned by a titled
 * window. Only LINE runs in this bottle. Exits once LINE.exe is gone, so the bottle can shut down.
 *
 * Build: x86_64-w64-mingw32-gcc -O2 -s -municode -mwindows line-shadow-fix.c -o line-shadow-fix.exe
 */
#include <windows.h>
#include <tlhelp32.h>
#include <shellapi.h>
#include <wchar.h>

static void hide_if_shadow(HWND w)
{
    RECT r;
    WCHAR title[16];
    HWND owner;

    if (!IsWindowVisible(w) || !(GetWindowLongW(w, GWL_STYLE) & WS_POPUP)) return;
    if (!GetWindowRect(w, &r)) return;
    if (r.right - r.left > 16 && r.bottom - r.top > 16) return;
    owner = GetWindow(w, GW_OWNER);
    /* Main window, pop-out chats, viewers: any titled LINE window. */
    if (!owner || !GetWindowTextW(owner, title, 16)) return;
    ShowWindowAsync(w, SW_HIDE);
}

static void CALLBACK on_show(HWINEVENTHOOK hook, DWORD event, HWND w, LONG object,
                             LONG child, DWORD thread, DWORD time)
{
    if (w && object == OBJID_WINDOW && child == CHILDID_SELF) hide_if_shadow(w);
}

static BOOL CALLBACK each_window(HWND w, LPARAM unused)
{
    hide_if_shadow(w);
    return TRUE;
}

static BOOL line_is_running(void)
{
    PROCESSENTRY32W p = { .dwSize = sizeof(p) };
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    BOOL found = FALSE;

    if (snap == INVALID_HANDLE_VALUE) return TRUE;
    if (Process32FirstW(snap, &p))
        do {
            if (!_wcsicmp(p.szExeFile, L"LINE.exe")) found = TRUE;
        } while (!found && Process32NextW(snap, &p));
    CloseHandle(snap);
    return found;
}

/* The Linux launcher creates this file to ask for LINE's window. Starting LINE
 * from inside the bottle makes the running copy show itself, as on Windows. */
static void open_line_if_asked(void)
{
    WCHAR path[MAX_PATH];

    if (!DeleteFileW(L"C:\\line-shadow-fix\\open.request")) return;
    if (ExpandEnvironmentStringsW(L"%LOCALAPPDATA%\\LINE\\bin\\LineLauncher.exe", path, MAX_PATH))
        ShellExecuteW(NULL, L"open", path, NULL, NULL, SW_SHOWNORMAL);
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, PWSTR cmd, int show)
{
    MSG msg;
    int missing = 0;
    UINT_PTR slow;

    CreateMutexW(NULL, TRUE, L"LineShadowFix");
    if (GetLastError() == ERROR_ALREADY_EXISTS) return 0;

    SetWinEventHook(EVENT_OBJECT_SHOW, EVENT_OBJECT_SHOW, NULL, on_show, 0, 0,
                    WINEVENT_OUTOFCONTEXT);
    EnumWindows(each_window, 0);
    DeleteFileW(L"C:\\line-shadow-fix\\open.request");
    slow = SetTimer(NULL, 0, 5000, NULL);
    SetTimer(NULL, 0, 500, NULL);

    while (GetMessageW(&msg, NULL, 0, 0) > 0) {
        if (msg.message == WM_TIMER && msg.wParam != slow) open_line_if_asked();
        if (msg.message == WM_TIMER && msg.wParam == slow) {
            /* Safety net for missed events, and exit about a minute after LINE quits. */
            EnumWindows(each_window, 0);
            missing = line_is_running() ? 0 : missing + 1;
            if (missing >= 12) break;
        }
        DispatchMessageW(&msg);
    }
    return 0;
}
