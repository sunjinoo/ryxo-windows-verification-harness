// A window that presents frames with no GPU at all: D3D11 created with D3D_DRIVER_TYPE_WARP, a real swap chain on a
// real HWND, and Present() called in a loop. Its purpose is to make PresentMon observe DXGI presents on a machine whose
// only adapter is a virtual display, so the app's own CSV reader can be fed rows that a person did not type.
//
//   warp-present.exe <seconds>
//
// Prints one line when it starts presenting and one when it stops, with the frame count, so the log says what happened
// even when no capture tool is watching.
#include <windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <cstdio>
#include <cstdlib>

#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "user32.lib")

static LRESULT CALLBACK WndProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProc(h, m, w, l);
}

int WINAPI WinMain(HINSTANCE inst, HINSTANCE, LPSTR cmd, int) {
    int seconds = 10;
    if (cmd && *cmd) { int v = atoi(cmd); if (v > 0) seconds = v; }

    WNDCLASSW wc = {};
    wc.lpfnWndProc = WndProc;
    wc.hInstance = inst;
    wc.lpszClassName = L"WarpPresentWindow";
    RegisterClassW(&wc);
    HWND hwnd = CreateWindowExW(0, wc.lpszClassName, L"warp-present", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
        CW_USEDEFAULT, CW_USEDEFAULT, 640, 480, nullptr, nullptr, inst, nullptr);
    if (!hwnd) { printf("FAIL: no window\n"); return 2; }
    ShowWindow(hwnd, SW_SHOW);
    UpdateWindow(hwnd);

    ID3D11Device* dev = nullptr;
    ID3D11DeviceContext* ctx = nullptr;
    D3D_FEATURE_LEVEL got = {};
    HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, 0, nullptr, 0, D3D11_SDK_VERSION,
        &dev, &got, &ctx);
    if (FAILED(hr)) { printf("FAIL: D3D11CreateDevice(WARP) 0x%08lx\n", (unsigned long)hr); return 3; }
    printf("device: WARP, feature level 0x%04x\n", (unsigned)got);

    IDXGIDevice* dxgiDev = nullptr;
    dev->QueryInterface(__uuidof(IDXGIDevice), (void**)&dxgiDev);
    IDXGIAdapter* adapter = nullptr;
    dxgiDev->GetAdapter(&adapter);
    IDXGIFactory2* factory = nullptr;
    adapter->GetParent(__uuidof(IDXGIFactory2), (void**)&factory);

    DXGI_SWAP_CHAIN_DESC1 scd = {};
    scd.Width = 640; scd.Height = 480;
    scd.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    scd.SampleDesc.Count = 1;
    scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    scd.BufferCount = 2;
    scd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    IDXGISwapChain1* sc = nullptr;
    hr = factory->CreateSwapChainForHwnd(dev, hwnd, &scd, nullptr, nullptr, &sc);
    if (FAILED(hr)) { printf("FAIL: CreateSwapChainForHwnd 0x%08lx\n", (unsigned long)hr); return 4; }

    ID3D11Texture2D* back = nullptr;
    sc->GetBuffer(0, __uuidof(ID3D11Texture2D), (void**)&back);
    ID3D11RenderTargetView* rtv = nullptr;
    dev->CreateRenderTargetView(back, nullptr, &rtv);

    printf("presenting for %d s\n", seconds);
    fflush(stdout);
    LARGE_INTEGER freq, t0, now;
    QueryPerformanceFrequency(&freq);
    QueryPerformanceCounter(&t0);
    int frames = 0;
    for (;;) {
        QueryPerformanceCounter(&now);
        double el = double(now.QuadPart - t0.QuadPart) / double(freq.QuadPart);
        if (el >= seconds) break;
        MSG msg;
        while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessage(&msg); }
        float c = float(frames % 120) / 120.0f;
        FLOAT col[4] = { c, 0.25f, 1.0f - c, 1.0f };
        ctx->ClearRenderTargetView(rtv, col);
        sc->Present(1, 0);
        frames++;
        Sleep(8);
    }
    printf("frames presented: %d\n", frames);
    fflush(stdout);
    return 0;
}
