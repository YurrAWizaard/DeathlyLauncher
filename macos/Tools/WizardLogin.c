#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
#include <windows.h>
#include <stdint.h>
#include <wchar.h>

enum { MAX_FIELD_BYTES = 512, CONTROL_COUNT = 3 };
static const int controlIDs[CONTROL_COUNT] = {1014, 1015, 1012};

typedef struct {
    HWND dialog;
    HWND controls[CONTROL_COUNT];
    HWND focus;
    DWORD inputTick;
    DWORD thread;
    DWORD pid;
    HANDLE process;
    HANDLE job;
    FILETIME created;
    char bank;
} Form;

static BOOL hasClass(HWND window, const WCHAR *expected)
{
    WCHAR name[32];
    return GetClassNameW(window, name, ARRAYSIZE(name)) &&
           lstrcmpiW(name, expected) == 0;
}

static char imageBank(HANDLE process, DWORD pid)
{
#ifdef WIZARD_LOGIN_FIXTURE
    (void)pid;
    WCHAR current[1024], target[1024];
    DWORD currentSize = ARRAYSIZE(current), targetSize = ARRAYSIZE(target);
    if (!QueryFullProcessImageNameW(GetCurrentProcess(), 0, current, &currentSize) ||
        !QueryFullProcessImageNameW(process, 0, target, &targetSize))
        return 0;
    return lstrcmpiW(current, target) == 0 ? 'A' : 0;
#else
    (void)pid;
    WCHAR path[1024];
    DWORD size = ARRAYSIZE(path);
    if (!QueryFullProcessImageNameW(process, 0, path, &size))
        return 0;
    if (lstrcmpiW(path,
                 L"C:\\ProgramData\\KingsIsle Entertainment\\Wizard101\\PatchClient\\BankA\\WizardLauncher.exe") == 0)
        return 'A';
    if (lstrcmpiW(path,
                 L"C:\\ProgramData\\KingsIsle Entertainment\\Wizard101\\PatchClient\\BankB\\WizardLauncher.exe") == 0)
        return 'B';
    return 0;
#endif
}

static BOOL processCreation(HANDLE process, FILETIME *created)
{
    FILETIME exited, kernel, user;
    return WaitForSingleObject(process, 0) == WAIT_TIMEOUT &&
           GetProcessTimes(process, created, &exited, &kernel, &user);
}

static BOOL CALLBACK locateControl(HWND window, LPARAM context)
{
    Form *form = (Form *)context;
    for (int index = 0; index < CONTROL_COUNT; ++index) {
        if (GetDlgCtrlID(window) != controlIDs[index])
            continue;
        DWORD pid = 0;
        DWORD thread = GetWindowThreadProcessId(window, &pid);
        LONG_PTR style = GetWindowLongPtrW(window, GWL_STYLE);
        if (form->controls[index] || thread != form->thread || pid != form->pid ||
            !IsWindowVisible(window) ||
            !hasClass(window, index == 2 ? L"Button" : L"Edit") ||
            (index < 2 && (((style & ES_PASSWORD) != 0) != (index == 1) ||
                           (style & ES_READONLY) || !IsWindowEnabled(window)))) {
            form->controls[index] = NULL;
            return FALSE;
        }
        form->controls[index] = window;
    }
    return TRUE;
}

static BOOL locateControls(Form *form)
{
    ZeroMemory(form->controls, sizeof form->controls);
    // EnumChildWindows has no meaningful return value. The callback clears the
    // failing slot before stopping enumeration.
    EnumChildWindows(form->dialog, locateControl, (LPARAM)form);
    return form->controls[0] && form->controls[1] && form->controls[2];
}

static BOOL belongsToJob(HANDLE process, HANDLE job)
{
    BOOL member = FALSE;
    return IsProcessInJob(process, job, &member) && member;
}

typedef struct {
    HANDLE job;
    HWND unique;
    BOOL ambiguous;
} Dialogs;

static BOOL CALLBACK locateDialog(HWND window, LPARAM context)
{
    Dialogs *dialogs = (Dialogs *)context;
    if (!IsWindowVisible(window) || !hasClass(window, L"#32770"))
        return TRUE;
    Form candidate = {0};
    candidate.dialog = window;
    candidate.thread = GetWindowThreadProcessId(window, &candidate.pid);
    if (!candidate.thread)
        return TRUE;
    HANDLE process = OpenProcess(PROCESS_QUERY_INFORMATION, FALSE, candidate.pid);
    if (!process)
        return TRUE;
    BOOL matches = belongsToJob(process, dialogs->job) && imageBank(process, candidate.pid) != 0;
    CloseHandle(process);
    if (!matches)
        return TRUE;
    if (dialogs->unique) {
        dialogs->ambiguous = TRUE;
        return FALSE;
    }
    dialogs->unique = window;
    return TRUE;
}

static HWND uniqueDialog(HANDLE job)
{
    Dialogs dialogs = {.job = job};
    if (!EnumWindows(locateDialog, (LPARAM)&dialogs) || dialogs.ambiguous)
        return NULL;
    return dialogs.unique;
}

static BOOL currentFocus(const Form *form, HWND *focus, DWORD *inputTick)
{
    GUITHREADINFO gui = {.cbSize = sizeof gui};
    LASTINPUTINFO input = {.cbSize = sizeof input};
    if (!GetGUIThreadInfo(form->thread, &gui) || !GetLastInputInfo(&input) ||
        gui.hwndActive != form->dialog || !gui.hwndFocus ||
        !IsChild(form->dialog, gui.hwndFocus) || (gui.flags & ~GUI_CARETBLINKING) ||
        GetForegroundWindow() != form->dialog)
        return FALSE;
    *focus = gui.hwndFocus;
    *inputTick = input.dwTime;
    return TRUE;
}

static BOOL inspectForm(Form *form, HANDLE job)
{
    form->job = job;
    form->dialog = uniqueDialog(job);
    if (!form->dialog || GetForegroundWindow() != form->dialog)
        return FALSE;
    form->thread = GetWindowThreadProcessId(form->dialog, &form->pid);
    form->process = OpenProcess(PROCESS_QUERY_INFORMATION | SYNCHRONIZE,
                                FALSE, form->pid);
    if (!form->process)
        return FALSE;
    form->bank = imageBank(form->process, form->pid);
    return form->bank && belongsToJob(form->process, form->job) &&
           processCreation(form->process, &form->created) && locateControls(form) &&
           currentFocus(form, &form->focus, &form->inputTick);
}

static BOOL unchanged(const Form *form)
{
    Form current = *form;
    FILETIME created;
    DWORD pid = 0;
    if (GetForegroundWindow() != form->dialog || uniqueDialog(form->job) != form->dialog ||
        GetWindowThreadProcessId(form->dialog, &pid) != form->thread || pid != form->pid ||
        !belongsToJob(form->process, form->job) || !processCreation(form->process, &created) ||
        CompareFileTime(&created, &form->created) != 0 ||
        !locateControls(&current))
        return FALSE;
    for (int index = 0; index < CONTROL_COUNT; ++index) {
        if (current.controls[index] != form->controls[index])
            return FALSE;
    }
    return currentFocus(form, &current.focus, &current.inputTick) &&
           current.focus == form->focus && current.inputTick == form->inputTick;
}

static BOOL sendControl(HWND control, UINT message, LPARAM data, DWORD_PTR *result)
{
    return SendMessageTimeoutW(control, message, 0, data,
                              SMTO_ABORTIFHUNG | SMTO_BLOCK | SMTO_ERRORONEXIT,
                              500, result) != 0;
}

static BOOL pristine(const Form *form)
{
    for (int index = 0; index < 2; ++index) {
        DWORD_PTR modified = 0, mask = 0;
        if (!unchanged(form) ||
            !sendControl(form->controls[index], EM_GETMODIFY, 0, &modified) || modified ||
            !sendControl(form->controls[index], EM_GETPASSWORDCHAR, 0, &mask) ||
            ((mask != 0) != (index == 1)))
            return FALSE;
    }
    DWORD_PTR passwordLength = 0;
    return unchanged(form) &&
           sendControl(form->controls[1], WM_GETTEXTLENGTH, 0, &passwordLength) &&
           passwordLength == 0;
}

static BOOL submit(const Form *form, const WCHAR *username, const WCHAR *password)
{
    DWORD_PTR result = 0;
    DWORD_PTR userLength = 0, passwordLength = 0;
    return pristine(form) &&
           unchanged(form) &&
           sendControl(form->controls[0], WM_SETTEXT, (LPARAM)username, &result) && result &&
           unchanged(form) &&
           sendControl(form->controls[1], WM_SETTEXT, (LPARAM)password, &result) && result &&
           unchanged(form) &&
           sendControl(form->controls[0], WM_GETTEXTLENGTH, 0, &userLength) &&
           userLength == (DWORD_PTR)lstrlenW(username) && unchanged(form) &&
           sendControl(form->controls[1], WM_GETTEXTLENGTH, 0, &passwordLength) &&
           passwordLength == (DWORD_PTR)lstrlenW(password) &&
           IsWindowEnabled(form->controls[2]) && unchanged(form) &&
           sendControl(form->controls[2], BM_CLICK, 0, &result);
}

static BOOL readInput(HANDLE input, BYTE *data, DWORD length)
{
    while (length) {
        DWORD received = 0;
        if (!ReadFile(input, data, length, &received, NULL) || !received)
            return FALSE;
        data += received;
        length -= received;
    }
    return TRUE;
}

static uint32_t fieldLength(const BYTE *bytes)
{
    return (uint32_t)bytes[0] | (uint32_t)bytes[1] << 8 |
           (uint32_t)bytes[2] << 16 | (uint32_t)bytes[3] << 24;
}

static BOOL decodeField(const BYTE *bytes, DWORD length, WCHAR *value)
{
    for (DWORD index = 0; index < length; ++index) {
        if (bytes[index] == 0 || bytes[index] == '\r' || bytes[index] == '\n')
            return FALSE;
    }
    return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)bytes,
                               length, value, MAX_FIELD_BYTES) > 0;
}

typedef struct {
    HANDLE input;
    SRWLOCK lock;
    BOOL abandoned;
    DWORD userLength;
    DWORD passLength;
    BYTE bytes[MAX_FIELD_BYTES * 2];
} Packet;

static DWORD WINAPI readPacket(LPVOID context)
{
    Packet *packet = context;
    BYTE header[8] = {0};
    if (!readInput(packet->input, header, sizeof header))
        return 1;
    packet->userLength = fieldLength(header);
    packet->passLength = fieldLength(header + 4);
    if (!packet->userLength || packet->userLength > MAX_FIELD_BYTES ||
        !packet->passLength || packet->passLength > MAX_FIELD_BYTES)
        return 1;
    BYTE bytes[MAX_FIELD_BYTES * 2] = {0};
    DWORD length = packet->userLength + packet->passLength;
    BOOL received = readInput(packet->input, bytes, length);
    AcquireSRWLockExclusive(&packet->lock);
    if (received && !packet->abandoned)
        CopyMemory(packet->bytes, bytes, length);
    ReleaseSRWLockExclusive(&packet->lock);
    SecureZeroMemory(bytes, sizeof bytes);
    return received ? 0 : 1;
}

static BOOL receiveAndSubmit(HANDLE input, const Form *form)
{
    // Wine reports inherited Unix stdio as FILE_TYPE_PIPE but may implement
    // only synchronous ReadFile on it. Keep waiting off the verification thread.
    static Packet packet;
    packet.input = input;
    InitializeSRWLock(&packet.lock);
    ULONGLONG deadline = GetTickCount64() + 12000;
    HANDLE worker = CreateThread(NULL, 0, readPacket, &packet, 0, NULL);
    if (!worker)
        return FALSE;

    DWORD state = WAIT_TIMEOUT;
    while (GetTickCount64() < deadline && unchanged(form)) {
        state = WaitForSingleObject(worker, 25);
        if (state != WAIT_TIMEOUT)
            break;
    }
    if (state != WAIT_OBJECT_0) {
        AcquireSRWLockExclusive(&packet.lock);
        packet.abandoned = TRUE;
        SecureZeroMemory(packet.bytes, sizeof packet.bytes);
        ReleaseSRWLockExclusive(&packet.lock);
        CancelSynchronousIo(worker);
        state = WaitForSingleObject(worker, 100);
        if (state != WAIT_OBJECT_0) {
            // Some Wine builds cannot cancel a blocked inherited pipe read.
            // This one-shot helper owns the worker and must stop immediately.
#ifdef WIZARD_LOGIN_FIXTURE
            ExitProcess(9);
#else
            static const char stopped[] = "DLSTOP\n";
            DWORD written = 0;
            WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), stopped, sizeof stopped - 1, &written, NULL);
            ExitProcess(1);
#endif
        }
        CloseHandle(worker);
        SecureZeroMemory(&packet, sizeof packet);
        return FALSE;
    }

    DWORD readResult = 1;
    BOOL received = GetExitCodeThread(worker, &readResult) && readResult == 0;
    CloseHandle(worker);
    BOOL sent = FALSE;
    WCHAR username[MAX_FIELD_BYTES + 1] = {0};
    WCHAR password[MAX_FIELD_BYTES + 1] = {0};
    if (received && GetTickCount64() < deadline && unchanged(form) &&
        decodeField(packet.bytes, packet.userLength, username) &&
        decodeField(packet.bytes + packet.userLength, packet.passLength, password))
        sent = submit(form, username, password);
    SecureZeroMemory(&packet, sizeof packet);
    SecureZeroMemory(username, sizeof username);
    SecureZeroMemory(password, sizeof password);
    return sent;
}

#ifndef WIZARD_LOGIN_FIXTURE
static BOOL status(HANDLE output, const char *line, DWORD length)
{
    DWORD written = 0;
    return WriteFile(output, line, length, &written, NULL) && written == length;
}

static HANDLE startWizard(void)
{
    static const WCHAR application[] =
        L"C:\\ProgramData\\KingsIsle Entertainment\\Wizard101\\Wizard101.exe";
    static const WCHAR directory[] =
        L"C:\\ProgramData\\KingsIsle Entertainment\\Wizard101";
    HANDLE job = CreateJobObjectW(NULL, NULL);
    if (!job)
        return NULL;

    STARTUPINFOW startup = {.cb = sizeof startup};
    PROCESS_INFORMATION child = {0};
    if (!CreateProcessW(application, NULL, NULL, NULL, FALSE, CREATE_SUSPENDED,
                        NULL, directory, &startup, &child)) {
        CloseHandle(job);
        return NULL;
    }

    // Assign before the bootstrapper can start a patcher. Even if assignment
    // fails, let the bootstrapper run normally and stop the sign-in helper.
    BOOL assigned = AssignProcessToJobObject(job, child.hProcess);
    BOOL resumed = ResumeThread(child.hThread) != (DWORD)-1;
    CloseHandle(child.hThread);
    CloseHandle(child.hProcess);
    if (!assigned || !resumed) {
        CloseHandle(job);
        return NULL;
    }
    return job;
}

int main(int argc, char **argv)
{
    (void)argv;
    HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
    HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
    ULONGLONG deadline = GetTickCount64() + 60000;
    BOOL sent = FALSE;
    HANDLE job = NULL;
    if (argc == 1 && GetFileType(input) == FILE_TYPE_PIPE && GetFileType(output) == FILE_TYPE_PIPE)
        job = startWizard();
    if (job) {
        while (GetTickCount64() < deadline) {
            Form form = {0};
            if (inspectForm(&form, job)) {
                ULONGLONG stableUntil = GetTickCount64() + 750;
                while (GetTickCount64() < stableUntil && unchanged(&form))
                    Sleep(25);
                if (GetTickCount64() < deadline && GetTickCount64() >= stableUntil &&
                    pristine(&form) &&
                    status(output, form.bank == 'A' ? "DLREADYA\n" : "DLREADYB\n", 9))
                    sent = receiveAndSubmit(input, &form);
                CloseHandle(form.process);
                break;
            }
            if (form.process)
                CloseHandle(form.process);
            Sleep(50);
        }
    }
    if (job)
        CloseHandle(job);
    status(output, sent ? "DLSENT\n" : "DLSTOP\n", 7);
    return sent ? 0 : 1;
}
#endif
