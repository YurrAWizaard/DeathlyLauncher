#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
#include <windows.h>
#include <stdint.h>
#include <wchar.h>
#include <string.h>

// Quick sign-in for directly started US standalone game clients, matching the
// Windows DeathlyLauncher quick route. The client draws its own login screen,
// so it has no child controls: characters go to its top-level window as
// WM_CHAR, and Tab and Enter as whole key presses. Nothing depends on focus.
enum { MAX_FIELD_BYTES = 512, CLEAR_COUNT = 40 };
typedef struct {
    const char *argument;
    const WCHAR *windowClass;
    const WCHAR *readyTitle;
    const WCHAR *imagePath;
} Profile;

static const Profile profiles[] = {
    {"wizardUS", L"Wizard Graphical Client", L"Wizard101",
     L"C:\\ProgramData\\KingsIsle Entertainment\\Wizard101\\Bin\\WizardGraphicalClient.exe"},
    {"pirateUS", L"Client", L"Pirate101",
     L"C:\\ProgramData\\KingsIsle Entertainment\\Pirate101\\Bin\\Pirate.exe"}
};
static const Profile *profile;

static const Profile *selectProfile(const char *argument)
{
    for (size_t index = 0; index < ARRAYSIZE(profiles); ++index) {
        if (strcmp(argument, profiles[index].argument) == 0)
            return &profiles[index];
    }
    return NULL;
}

typedef struct {
    HWND window;
    DWORD thread;
    DWORD pid;
    HANDLE process;
    FILETIME created;
} Client;

static BOOL hasClass(HWND window, const WCHAR *expected)
{
    WCHAR name[64];
    return GetClassNameW(window, name, ARRAYSIZE(name)) &&
           lstrcmpW(name, expected) == 0;
}

static BOOL clientImage(HANDLE process, BOOL *known)
{
    WCHAR path[1024];
    DWORD size = ARRAYSIZE(path);
    *known = QueryFullProcessImageNameW(process, 0, path, &size);
    if (!*known)
        return FALSE;
#ifdef WIZARD_LOGIN_FIXTURE
    WCHAR current[1024];
    DWORD currentSize = ARRAYSIZE(current);
    return QueryFullProcessImageNameW(GetCurrentProcess(), 0, current, &currentSize) &&
           lstrcmpiW(current, path) == 0;
#else
    return lstrcmpiW(path, profile->imagePath) == 0;
#endif
}

static BOOL processCreation(HANDLE process, FILETIME *created)
{
    FILETIME exited, kernel, user;
    return WaitForSingleObject(process, 0) == WAIT_TIMEOUT &&
           GetProcessTimes(process, created, &exited, &kernel, &user);
}

typedef struct {
    HWND unique;
    BOOL ambiguous;
} Windows;

static BOOL CALLBACK locateWindow(HWND window, LPARAM context)
{
    Windows *windows = (Windows *)context;
    // The splash screen has its own class and is never a login target.
    if (!IsWindowVisible(window) || !hasClass(window, profile->windowClass))
        return TRUE;
    DWORD pid = 0;
    if (!GetWindowThreadProcessId(window, &pid)) {
        windows->ambiguous = TRUE;
        return FALSE;
    }
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!process) {
        windows->ambiguous = TRUE;
        return FALSE;
    }
    BOOL known = FALSE;
    BOOL matches = clientImage(process, &known);
    CloseHandle(process);
    if (!known) {
        windows->ambiguous = TRUE;
        return FALSE;
    }
    if (!matches)
        return TRUE;
    if (windows->unique) {
        windows->ambiguous = TRUE;
        return FALSE;
    }
    windows->unique = window;
    return TRUE;
}

// Exactly one visible game window from the installed client. With two the
// credentials could reach the wrong account, so stop instead.
static HWND uniqueWindow(BOOL *ambiguous)
{
    Windows windows = {0};
    BOOL enumerated = EnumWindows(locateWindow, (LPARAM)&windows);
    *ambiguous = windows.ambiguous || !enumerated;
    return *ambiguous ? NULL : windows.unique;
}

static BOOL inspectClient(Client *client, BOOL *ambiguous)
{
    client->window = uniqueWindow(ambiguous);
    if (!client->window)
        return FALSE;
    client->thread = GetWindowThreadProcessId(client->window, &client->pid);
    if (!client->thread)
        return FALSE;
    client->process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE,
                                  FALSE, client->pid);
    BOOL known = FALSE;
    return client->process && clientImage(client->process, &known) &&
           processCreation(client->process, &client->created);
}

static BOOL unchanged(const Client *client)
{
    FILETIME created;
    DWORD pid = 0;
    BOOL ambiguous = FALSE, known = FALSE;
    return IsWindow(client->window) && IsWindowVisible(client->window) &&
           uniqueWindow(&ambiguous) == client->window &&
           GetWindowThreadProcessId(client->window, &pid) == client->thread &&
           pid == client->pid && clientImage(client->process, &known) && processCreation(client->process, &created) &&
           CompareFileTime(&created, &client->created) == 0;
}

static BOOL titleReady(HWND window)
{
    WCHAR title[32];
    return GetWindowTextW(window, title, ARRAYSIZE(title)) &&
           lstrcmpW(title, profile->readyTitle) == 0;
}

static BOOL post(const Client *client, UINT message, WPARAM wparam, LPARAM lparam)
{
    DWORD_PTR ignored = 0;
    // A loading game can be slow to answer. Abort rather than type blind.
    return unchanged(client) && titleReady(client->window) &&
           SendMessageTimeoutW(client->window, message, wparam, lparam,
                               SMTO_ABORTIFHUNG | SMTO_BLOCK | SMTO_ERRORONEXIT,
                               5000, &ignored) != 0;
}

static BOOL typeText(const Client *client, const WCHAR *text)
{
    for (const WCHAR *c = text; *c; ++c) {
        if (!post(client, WM_CHAR, (WPARAM)*c, 0))
            return FALSE;
    }
    return TRUE;
}

// Clears a remembered value before typing, so it is replaced, not appended to.
static BOOL clearField(const Client *client)
{
    for (int index = 0; index < CLEAR_COUNT; ++index) {
        if (!post(client, WM_CHAR, VK_BACK, 0))
            return FALSE;
    }
    return TRUE;
}

// The login screen moves between fields on Tab going down and ignores a Tab
// that arrives as WM_CHAR alone, so send the whole key press.
static BOOL pressKey(const Client *client, WPARAM key)
{
    return post(client, WM_KEYDOWN, key, 1) &&
           post(client, WM_CHAR, key, 1) &&
           post(client, WM_KEYUP, key, (LPARAM)0xC0000001);
}

static BOOL submit(const Client *client, const WCHAR *username, const WCHAR *password)
{
    return unchanged(client) && clearField(client) && typeText(client, username) &&
           unchanged(client) && pressKey(client, VK_TAB) &&
           unchanged(client) && clearField(client) && typeText(client, password) &&
           unchanged(client) && pressKey(client, VK_RETURN);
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
        if (bytes[index] < 32 || bytes[index] == 127)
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

static BOOL receiveAndSubmit(HANDLE input, const Client *client)
{
    // Wine reports inherited Unix stdio as FILE_TYPE_PIPE but may implement
    // only synchronous ReadFile on it. Keep waiting off the verification thread.
    static Packet packet;
    packet.input = input;
    InitializeSRWLock(&packet.lock);
    ULONGLONG deadline = GetTickCount64() + 30000;
    HANDLE worker = CreateThread(NULL, 0, readPacket, &packet, 0, NULL);
    if (!worker)
        return FALSE;

    DWORD state = WAIT_TIMEOUT;
    while (GetTickCount64() < deadline && unchanged(client) && titleReady(client->window)) {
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
    if (received && decodeField(packet.bytes, packet.userLength, username) &&
        decodeField(packet.bytes + packet.userLength, packet.passLength, password)) {
        // Like Windows: let the login screen finish drawing before typing.
        ULONGLONG settle = GetTickCount64() + 1500;
        while (GetTickCount64() < settle && unchanged(client) && titleReady(client->window))
            Sleep(25);
        sent = GetTickCount64() >= settle && submit(client, username, password);
    }
    SecureZeroMemory(&packet, sizeof packet);
    SecureZeroMemory(username, sizeof username);
    SecureZeroMemory(password, sizeof password);
    return sent;
}

// Poll until one game window exists, then require a stable ready title.
// Abort if a target changes or multiple game windows exist.
static BOOL awaitClient(Client *client, ULONGLONG deadline)
{
    while (GetTickCount64() < deadline) {
        ZeroMemory(client, sizeof *client);
        BOOL ambiguous = FALSE;
        if (inspectClient(client, &ambiguous)) {
            ULONGLONG titleDeadline = GetTickCount64() + 60000;
            ULONGLONG stableUntil = 0;
            while (GetTickCount64() < deadline) {
                if (!unchanged(client))
                    break;
                if (titleReady(client->window)) {
                    if (!stableUntil)
                        stableUntil = GetTickCount64() + 750;
                    if (GetTickCount64() >= stableUntil)
                        return TRUE;
                } else if (stableUntil || GetTickCount64() >= titleDeadline) {
                    break;
                }
                Sleep(25);
            }
            CloseHandle(client->process);
            ZeroMemory(client, sizeof *client);
            return FALSE;
        }
        if (client->process)
            CloseHandle(client->process);
        BOOL targetDisappeared = client->window != NULL;
        ZeroMemory(client, sizeof *client);
        if (ambiguous || targetDisappeared)
            return FALSE;
        Sleep(250);
    }
    return FALSE;
}

#ifndef WIZARD_LOGIN_FIXTURE
static BOOL status(HANDLE output, const char *line, DWORD length)
{
    DWORD written = 0;
    return WriteFile(output, line, length, &written, NULL) && written == length;
}

int main(int argc, char **argv)
{
    profile = argc == 2 ? selectProfile(argv[1]) : NULL;
    HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
    HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
    BOOL sent = FALSE;
    if (profile && GetFileType(input) == FILE_TYPE_PIPE && GetFileType(output) == FILE_TYPE_PIPE) {
        Client client = {0};
        if (awaitClient(&client, GetTickCount64() + 120000)) {
            if (status(output, "DLREADYC\n", 9))
                sent = receiveAndSubmit(input, &client);
            CloseHandle(client.process);
        }
    }
    status(output, sent ? "DLSENT\n" : "DLSTOP\n", 7);
    return sent ? 0 : 1;
}
#endif
