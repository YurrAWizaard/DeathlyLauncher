// Build this executable separately from the production helper. It trusts only
// game windows owned by processes running the same fixture image.
#define WIZARD_LOGIN_FIXTURE
#include "../Tools/WizardLogin.c"
#include <stdio.h>
#include <string.h>

// A stand-in for the custom-drawn login screen: no child controls, a field
// index moved by a Tab key press, WM_CHAR text and Backspace, Enter submits.
static WCHAR fields[2][64];
static int field;
static int submitted = -1;

static void fixtureType(WCHAR c)
{
    size_t length = wcslen(fields[field]);
    if (c == VK_BACK) {
        if (length)
            fields[field][length - 1] = 0;
    } else if (c >= 32 && length + 1 < ARRAYSIZE(fields[field])) {
        fields[field][length] = c;
        fields[field][length + 1] = 0;
    }
}

static LRESULT CALLBACK fixtureClient(HWND window, UINT message, WPARAM wparam, LPARAM lparam)
{
    switch (message) {
    case WM_TIMER:
        KillTimer(window, wparam);
        if (wparam == 1)
            SetWindowTextW(window, profile->readyTitle);
        else
            PostQuitMessage(submitted);
        return 0;
    case WM_KEYDOWN:
        if (wparam == VK_TAB)
            field = 1;
        // Like the game, keep running after Enter so the key-up still arrives.
        if (wparam == VK_RETURN && submitted < 0) {
            submitted = lstrcmpW(fields[0], L"fake-user") == 0 &&
                        lstrcmpW(fields[1], L"fake-pass") == 0 ? 0 : 21;
            SetTimer(window, 2, 300, NULL);
        }
        return 0;
    case WM_CHAR:
        if (!titleReady(window)) {
            PostQuitMessage(26);
            return 0;
        }
        // A Tab or Enter arriving as WM_CHAR alone does nothing, as in the game.
        if (wparam != VK_TAB && wparam != VK_RETURN)
            fixtureType((WCHAR)wparam);
        return 0;
    case WM_CLOSE:
        PostQuitMessage(22);
        return 0;
    }
    return DefWindowProcW(window, message, wparam, lparam);
}

static int runClient(BOOL loading)
{
    WNDCLASSW type = {.lpfnWndProc = fixtureClient, .hInstance = GetModuleHandleW(NULL),
                      .lpszClassName = profile->windowClass};
    if (!RegisterClassW(&type))
        return 20;
    // A remembered username must be replaced, not appended to.
    lstrcpyW(fields[0], L"remembered");
    HWND window = CreateWindowExW(0, profile->windowClass, L"Client", WS_OVERLAPPEDWINDOW,
                                  40, 40, 320, 200, NULL, NULL, GetModuleHandleW(NULL), NULL);
    if (!window)
        return 20;
    ShowWindow(window, SW_SHOWNOACTIVATE);
    // The real client is titled "Client" while loading.
    if (!loading)
        SetTimer(window, 1, 800, NULL);
    MSG message;
    int result;
    while ((result = GetMessageW(&message, NULL, 0, 0)) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return result == 0 ? (int)message.wParam : 23;
}

static BOOL startClientImage(PROCESS_INFORMATION *child, BOOL loading, const WCHAR *otherImage)
{
    WCHAR application[MAX_PATH];
    WCHAR command[64];
    const WCHAR *argument = profile == &profiles[0] ? L"wizardUS" : L"pirateUS";
    if (swprintf(command, ARRAYSIZE(command), L"WizardLoginFixture.exe %ls %ls", loading ? L"--loading" : L"--client", argument) < 0)
        return FALSE;
    STARTUPINFOW startup = {.cb = sizeof startup};
    DWORD length = GetModuleFileNameW(NULL, application, ARRAYSIZE(application));
    return length && length < ARRAYSIZE(application) &&
           CreateProcessW(otherImage ? otherImage : application, command, NULL, NULL, FALSE, 0, NULL, NULL, &startup, child);
}

static BOOL startClient(PROCESS_INFORMATION *child)
{
    return startClientImage(child, FALSE, NULL);
}

static void stopClient(PROCESS_INFORMATION *child)
{
    TerminateProcess(child->hProcess, 1);
    WaitForSingleObject(child->hProcess, 3000);
    CloseHandle(child->hThread);
    CloseHandle(child->hProcess);
}

static BOOL fakePacket(const Client *client)
{
    BYTE packet[] = {9, 0, 0, 0, 9, 0, 0, 0,
                     'f','a','k','e','-','u','s','e','r',
                     'f','a','k','e','-','p','a','s','s'};
    HANDLE input = NULL, writer = NULL;
    DWORD written = 0;
    if (!CreatePipe(&input, &writer, NULL, 0))
        return FALSE;
    BOOL sent = WriteFile(writer, packet, sizeof packet, &written, NULL) &&
                written == sizeof packet && receiveAndSubmit(input, client);
    CloseHandle(writer);
    CloseHandle(input);
    return sent;
}

static int exerciseProfile(void)
{

    // Delivery: wait for the ready title, then type into the unfocused window.
    PROCESS_INFORMATION first = {0};
    if (!startClient(&first))
        return 1;
    Client client = {0};
    if (!awaitClient(&client, GetTickCount64() + 15000) || !titleReady(client.window)) {
        printf("fixture could not find a ready client window\n");
        stopClient(&first);
        return 2;
    }
    BOOL sent = fakePacket(&client);
    CloseHandle(client.process);
    DWORD code = 1;
    if (!sent || WaitForSingleObject(first.hProcess, 5000) != WAIT_OBJECT_0 ||
        !GetExitCodeProcess(first.hProcess, &code) || code != 0) {
        printf("fixture delivery failed: sent=%d client=%lu\n", sent, code);
        stopClient(&first);
        return 3;
    }
    CloseHandle(first.hThread);
    CloseHandle(first.hProcess);

    // Two game windows are ambiguous: nothing is typed into either.
    PROCESS_INFORMATION one = {0}, two = {0};
    if (!startClient(&one) || !startClient(&two))
        return 4;
    Sleep(1500);
    Client ambiguous = {0};
    BOOL conflict = FALSE;
    BOOL found = inspectClient(&ambiguous, &conflict);
    if (ambiguous.process)
        CloseHandle(ambiguous.process);
    BOOL bothRunning = WaitForSingleObject(one.hProcess, 0) == WAIT_TIMEOUT &&
                       WaitForSingleObject(two.hProcess, 0) == WAIT_TIMEOUT;
    stopClient(&one);
    stopClient(&two);
    if (found || !conflict || !bothRunning) {
        printf("fixture accepted ambiguous windows: found=%d running=%d\n", found, bothRunning);
        return 5;
    }

    // A window that closes before typing stops the attempt.
    PROCESS_INFORMATION closing = {0};
    if (!startClient(&closing))
        return 6;
    Client gone = {0};
    if (!awaitClient(&gone, GetTickCount64() + 15000)) {
        stopClient(&closing);
        return 7;
    }
    stopClient(&closing);
    if (fakePacket(&gone)) {
        CloseHandle(gone.process);
        return 8;
    }
    CloseHandle(gone.process);

    // A matching class and title in a different executable must be excluded.
    WCHAR original[MAX_PATH], alternate[MAX_PATH], temp[MAX_PATH];
    DWORD originalLength = GetModuleFileNameW(NULL, original, ARRAYSIZE(original));
    DWORD tempLength = GetTempPathW(ARRAYSIZE(temp), temp);
    if (!originalLength || originalLength >= ARRAYSIZE(original) ||
        !tempLength || tempLength >= ARRAYSIZE(temp) ||
        !GetTempFileNameW(temp, L"dlg", 0, alternate) ||
        !CopyFileW(original, alternate, FALSE))
        return 10;
    PROCESS_INFORMATION wrongOwner = {0};
    if (!startClientImage(&wrongOwner, FALSE, alternate)) {
        DeleteFileW(alternate);
        return 11;
    }
    Sleep(1500);
    Client rejected = {0};
    BOOL unrelated = FALSE;
    found = inspectClient(&rejected, &unrelated);
    if (rejected.process)
        CloseHandle(rejected.process);
    stopClient(&wrongOwner);
    DeleteFileW(alternate);
    if (found || unrelated)
        return 12;

    // A client whose title never becomes ready cannot reach the packet stage.
    PROCESS_INFORMATION waiting = {0};
    if (!startClientImage(&waiting, TRUE, NULL))
        return 13;
    Client loading = {0};
    found = awaitClient(&loading, GetTickCount64() + 2500);
    if (loading.process)
        CloseHandle(loading.process);
    BOOL stillRunning = WaitForSingleObject(waiting.hProcess, 0) == WAIT_TIMEOUT;
    stopClient(&waiting);
    if (found || !stillRunning)
        return 14;

    printf("%s fixture passed\n", profile->argument);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 3 && (strcmp(argv[1], "--client") == 0 || strcmp(argv[1], "--loading") == 0)) {
        profile = selectProfile(argv[2]);
        return profile ? runClient(strcmp(argv[1], "--loading") == 0) : 24;
    }
    if (argc != 1 || selectProfile("WizardUS") || selectProfile("pirate") ||
        selectProfile("") || selectProfile("wizardEU"))
        return 25;
    for (size_t index = 0; index < ARRAYSIZE(profiles); ++index) {
        profile = &profiles[index];
        int result = exerciseProfile();
        if (result)
            return result;
    }
    return 0;
}
