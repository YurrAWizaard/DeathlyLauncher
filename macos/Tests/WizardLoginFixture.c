// Build this executable separately from the production helper. It trusts only
// processes running the same fixture image and belonging to its private job.
#define WIZARD_LOGIN_FIXTURE
#include "../Tools/WizardLogin.c"
#include <stdio.h>
#include <string.h>

static unsigned clicks;
static HWND edits[2];
static BOOL childDialog;
static const UINT changeForeground = WM_APP + 1;
static const UINT verifyUntouched = WM_APP + 2;

static BOOL hasFakeText(void)
{
    WCHAR value[32];
    return GetWindowTextW(edits[0], value, ARRAYSIZE(value)) &&
           lstrcmpW(value, L"fake-user") == 0 &&
           GetWindowTextW(edits[1], value, ARRAYSIZE(value)) &&
           lstrcmpW(value, L"fake-pass") == 0;
}

static INT_PTR CALLBACK fixtureDialog(HWND window, UINT message, WPARAM wparam, LPARAM lparam)
{
    (void)lparam;
    if (message == WM_COMMAND && LOWORD(wparam) == 1012 && HIWORD(wparam) == BN_CLICKED) {
        ++clicks;
        if (childDialog)
            SetTimer(window, 1, 150, NULL);
        return TRUE;
    }
    if (childDialog && message == WM_TIMER && wparam == 1) {
        PostQuitMessage(clicks == 1 && hasFakeText() ? 0 : 21);
        return TRUE;
    }
    if (childDialog && message == changeForeground) {
        HWND other = CreateWindowExW(0, L"STATIC", L"Fixture focus", WS_OVERLAPPEDWINDOW,
                                    20, 20, 200, 150, NULL, NULL, GetModuleHandleW(NULL), NULL);
        if (!other)
            return FALSE;
        ShowWindow(other, SW_SHOW);
        SetForegroundWindow(other);
        SetWindowLongPtrW(window, DWLP_MSGRESULT, GetForegroundWindow() == other);
        return TRUE;
    }
    if (childDialog && message == verifyUntouched) {
        PostQuitMessage(!clicks && !GetWindowTextLengthW(edits[0]) &&
                        !GetWindowTextLengthW(edits[1]) ? 0 : 22);
        SetWindowLongPtrW(window, DWLP_MSGRESULT, TRUE);
        return TRUE;
    }
    return FALSE;
}

static HWND createDialog(void)
{
    struct {
        DLGTEMPLATE dialog;
        WORD menu;
        WORD windowClass;
        WORD title;
    } definition = {
        .dialog = {.style = WS_POPUP | WS_CAPTION | DS_MODALFRAME,
                   .cx = 190, .cy = 80}
    };
    return CreateDialogIndirectParamW(GetModuleHandleW(NULL), &definition.dialog,
                                      NULL, fixtureDialog, 0);
}

static HWND addControl(HWND dialog, int id, const WCHAR *className, DWORD style, int y)
{
    return CreateWindowExW(0, className, L"", WS_CHILD | WS_VISIBLE | WS_TABSTOP | style,
                           15, y, 150, 24, dialog, (HMENU)(INT_PTR)id,
                           GetModuleHandleW(NULL), NULL);
}

static HWND showDialog(HWND *button)
{
    HWND dialog = createDialog();
    edits[0] = addControl(dialog, 1014, L"Edit", ES_AUTOHSCROLL, 8);
    edits[1] = addControl(dialog, 1015, L"Edit", ES_AUTOHSCROLL | ES_PASSWORD, 35);
    *button = addControl(dialog, 1012, L"Button", BS_PUSHBUTTON, 62);
    if (!dialog || !edits[0] || !edits[1] || !*button)
        return NULL;
    ShowWindow(dialog, SW_SHOW);
    SetForegroundWindow(dialog);
    SetFocus(edits[0]);
    return dialog;
}

static int runChildDialog(void)
{
    HWND button;
    childDialog = TRUE;
    if (!showDialog(&button))
        return 20;
    MSG message;
    int result;
    while ((result = GetMessageW(&message, NULL, 0, 0)) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return result == 0 ? (int)message.wParam : 23;
}

static BOOL fakePacket(const Form *form)
{
    BYTE packet[] = {9, 0, 0, 0, 9, 0, 0, 0,
                     'f','a','k','e','-','u','s','e','r',
                     'f','a','k','e','-','p','a','s','s'};
    HANDLE input = NULL, writer = NULL;
    DWORD written = 0;
    if (!CreatePipe(&input, &writer, NULL, 0))
        return FALSE;
    BOOL sent = WriteFile(writer, packet, sizeof packet, &written, NULL) &&
                written == sizeof packet && receiveAndSubmit(input, form);
    CloseHandle(writer);
    CloseHandle(input);
    return sent;
}

static BOOL verifyChild(HANDLE job, BOOL expected)
{
    WCHAR application[MAX_PATH];
    WCHAR command[] = L"WizardLoginFixture.exe --child";
    STARTUPINFOW startup = {.cb = sizeof startup};
    PROCESS_INFORMATION child = {0};
    DWORD length = GetModuleFileNameW(NULL, application, ARRAYSIZE(application));
    if (!length || length == ARRAYSIZE(application) ||
        !CreateProcessW(application, command, NULL, NULL, FALSE, CREATE_SUSPENDED,
                        NULL, NULL, &startup, &child))
        return FALSE;
    BOOL member = FALSE;
    BOOL matches = IsProcessInJob(child.hProcess, job, &member) && member == expected;
    // Stop the synthetic child only. It never ran and owns no dialog.
    TerminateProcess(child.hProcess, 0);
    CloseHandle(child.hThread);
    CloseHandle(child.hProcess);
    return matches;
}

static BOOL crossProcessCase(HANDLE job, BOOL reject)
{
    WCHAR application[MAX_PATH];
    WCHAR command[] = L"WizardLoginFixture.exe --dialog";
    STARTUPINFOW startup = {.cb = sizeof startup};
    PROCESS_INFORMATION child = {0};
    DWORD length = GetModuleFileNameW(NULL, application, ARRAYSIZE(application));
    if (!length || length == ARRAYSIZE(application) ||
        !CreateProcessW(application, command, NULL, NULL, FALSE, 0,
                        NULL, NULL, &startup, &child))
        return FALSE;

    Form form = {0};
    ULONGLONG deadline = GetTickCount64() + 5000;
    BOOL acquired = FALSE;
    while (GetTickCount64() < deadline) {
        if (inspectForm(&form, job) && form.pid == child.dwProcessId && pristine(&form)) {
            acquired = TRUE;
            break;
        }
        if (form.process)
            CloseHandle(form.process);
        ZeroMemory(&form, sizeof form);
        Sleep(25);
    }

    BOOL checked = FALSE;
    if (acquired) {
        if (reject) {
            DWORD_PTR changed = 0, verified = 0;
            checked = sendControl(form.dialog, changeForeground, 0, &changed) && changed &&
                      GetForegroundWindow() != form.dialog && !fakePacket(&form) &&
                      sendControl(form.dialog, verifyUntouched, 0, &verified) && verified;
        } else {
            checked = fakePacket(&form);
        }
        CloseHandle(form.process);
    }

    DWORD code = 1;
    if (!checked || WaitForSingleObject(child.hProcess, 3000) != WAIT_OBJECT_0)
        TerminateProcess(child.hProcess, 1);
    else
        GetExitCodeProcess(child.hProcess, &code);
    CloseHandle(child.hThread);
    CloseHandle(child.hProcess);
    if (!checked || code != 0)
        printf("cross-process fixture failed: reject=%d acquired=%d checked=%d child=%lu\n",
               reject, acquired, checked, code);
    return checked && code == 0;
}

int main(int argc, char **argv)
{
    if (argc == 2 && strcmp(argv[1], "--dialog") == 0)
        return runChildDialog();
    if (argc != 1)
        return 0;
    HANDLE job = CreateJobObjectW(NULL, NULL);
    if (!job || !verifyChild(job, FALSE) ||
        !AssignProcessToJobObject(job, GetCurrentProcess()) ||
        !verifyChild(job, TRUE)) {
        puts("fixture could not verify job membership and exclusion");
        return 10;
    }
    HWND button;
    HWND dialog = showDialog(&button);
    if (!dialog)
        return 1;

    Form form = {0};
    if (!inspectForm(&form, job) || !pristine(&form)) {
        GUITHREADINFO gui = {.cbSize = sizeof gui};
        GetGUIThreadInfo(GetCurrentThreadId(), &gui);
        printf("fixture could not acquire its foreground dialog: unique=%d foreground=%d "
               "member=%d active=%d focus=%d gui=%lu\n",
               uniqueDialog(job) == dialog, GetForegroundWindow() == dialog,
               form.process && belongsToJob(form.process, job), gui.hwndActive == dialog,
               gui.hwndFocus == edits[0], gui.flags);
        return 2;
    }

    SetFocus(edits[1]);
    if (fakePacket(&form) || clicks)
        return 3;
    SetFocus(edits[0]);
    SendMessageW(edits[0], EM_SETMODIFY, TRUE, 0);
    if (fakePacket(&form) || clicks)
        return 4;
    SendMessageW(edits[0], EM_SETMODIFY, FALSE, 0);

    HWND duplicate = addControl(dialog, 1014, L"Edit", 0, 90);
    if (!duplicate || unchanged(&form) || clicks)
        return 5;
    DestroyWindow(duplicate);

    EnableWindow(button, FALSE);
    if (fakePacket(&form) || clicks)
        return 6;
    EnableWindow(button, TRUE);
    SetWindowTextW(edits[1], L"");
    HANDLE inherited = GetStdHandle(STD_INPUT_HANDLE);
    BOOL sent = GetFileType(inherited) == FILE_TYPE_PIPE
                    ? receiveAndSubmit(inherited, &form)
                    : fakePacket(&form);
    if (!sent || clicks != 1)
        return 7;

    if (!hasFakeText())
        return 8;

    CloseHandle(form.process);
    DestroyWindow(dialog);
    if (!crossProcessCase(job, FALSE) || !crossProcessCase(job, TRUE))
        return 11;
    CloseHandle(job);
    puts("fixture passed");
    return 0;
}
