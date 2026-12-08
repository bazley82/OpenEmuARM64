// Copyright (c) 2026, OpenEmuARM64 / bazley82
// Native Apple Silicon (ARM64) + Metal 2 OpenEmu Core Plugin for PCSX2

#import "PCSX2GameCore.h"
#import <OpenEmuBase/OERingBuffer.h>
#import <OpenEmuBase/OETimingUtils.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

// PCSX2 headers
#include "common/Assertions.h"
#include "common/Console.h"
#include "common/CrashHandler.h"
#include "common/Error.h"
#include "common/FileSystem.h"
#include "common/MemorySettingsInterface.h"
#include "common/Path.h"
#include "common/ProgressCallback.h"
#include "common/SettingsWrapper.h"
#include "common/WindowInfo.h"

#include "pcsx2/Achievements.h"
#include "pcsx2/CDVD/CDVD.h"
#include "pcsx2/Config.h"
#include "pcsx2/GS.h"
#include "pcsx2/Host.h"
#include "pcsx2/ImGui/FullscreenUI.h"
#include "pcsx2/ImGui/ImGuiFullscreen.h"
#include "pcsx2/ImGui/ImGuiManager.h"
#include "pcsx2/Input/InputManager.h"
#include "pcsx2/MTGS.h"
#include "pcsx2/SIO/Pad/Pad.h"
#include "pcsx2/SIO/Pad/PadDualshock2.h"
#include "pcsx2/VMManager.h"

extern "C" {
void PCSX2_SetExternalMetalTarget(
    void* mtl_device,
    void* mtl_texture,
    void (*will_present)(void*),
    void (*did_present)(void*),
    void* ctx);

void PCSX2_SetOpenEmuAudioCallback(
    void (*cb)(const float* samples, uint32_t num_frames, void* ctx),
    void* ctx);
}

static constexpr u32 OE_PS2_WIDTH = 1280;
static constexpr u32 OE_PS2_HEIGHT = 960;

static MemorySettingsInterface s_settings_interface;
static __weak PCSX2GameCore* s_current_core = nil;
static std::atomic<bool> s_cpu_thread_running{false};
static std::thread::id s_cpu_thread_id;

static std::mutex s_cpu_queue_mutex;
static std::deque<std::function<void()>> s_cpu_queue;

static void DrainCPUQueue()
{
    std::deque<std::function<void()>> local;
    {
        std::lock_guard<std::mutex> lock(s_cpu_queue_mutex);
        local.swap(s_cpu_queue);
    }
    for (auto& fn : local)
    {
        if (fn)
            fn();
    }
}

// ============================================================================
// Metal Present & Audio Callbacks
// ============================================================================

static void OEWillPresentCallback(void* ctx)
{
    PCSX2GameCore* core = (__bridge PCSX2GameCore*)ctx;
    if (core)
        [core.renderDelegate willRenderFrameOnAlternateThread];
}

static void OEDidPresentCallback(void* ctx)
{
    PCSX2GameCore* core = (__bridge PCSX2GameCore*)ctx;
    if (core)
        [core.renderDelegate didRenderFrameOnAlternateThread];
}

static void OEAudioCallback(const float* samples, uint32_t num_frames, void* ctx)
{
    PCSX2GameCore* core = (__bridge PCSX2GameCore*)ctx;
    if (!core || !samples || num_frames == 0)
        return;

    int16_t pcm[256];
    uint32_t remaining = num_frames;
    const float* src = samples;

    while (remaining > 0)
    {
        uint32_t batch = std::min<uint32_t>(remaining, 128);
        for (uint32_t i = 0; i < batch * 2; ++i)
        {
            float v = std::clamp(src[i], -1.0f, 1.0f);
            pcm[i] = static_cast<int16_t>(v * 32767.0f);
        }
        [[core audioBufferAtIndex:0] write:pcm maxLength:batch * 2 * sizeof(int16_t)];
        src += batch * 2;
        remaining -= batch;
    }
}

// ============================================================================
// PCSX2 Host:: Interface Implementation
// ============================================================================

void Host::CommitBaseSettingChanges() {}
void Host::LoadSettings(SettingsInterface& si, std::unique_lock<std::mutex>& lock) {}
void Host::CheckForSettingsChanges(const Pcsx2Config& old_config) {}
bool Host::RequestResetSettings(bool folders, bool core, bool controllers, bool hotkeys, bool ui) { return false; }
void Host::SetDefaultUISettings(SettingsInterface& si) {}
bool Host::LocaleCircleConfirm() { return false; }

std::unique_ptr<ProgressCallback> Host::CreateHostProgressCallback()
{
    return ProgressCallback::CreateNullProgressCallback();
}

void Host::ReportInfoAsync(const std::string_view title, const std::string_view message)
{
    NSLog(@"[PCSX2 Info] %.*s: %.*s", (int)title.size(), title.data(), (int)message.size(), message.data());
}

void Host::ReportErrorAsync(const std::string_view title, const std::string_view message)
{
    NSLog(@"[PCSX2 Error] %.*s: %.*s", (int)title.size(), title.data(), (int)message.size(), message.data());
}

void Host::OpenURL(const std::string_view url) {}
bool Host::CopyTextToClipboard(const std::string_view text) { return false; }
std::string Host::GetTextFromClipboard() { return {}; }
void Host::BeginTextInput() {}
void Host::EndTextInput() {}
void Host::SetMouseLock(bool state) {}

void Host::PumpMessagesOnCPUThread()
{
    DrainCPUQueue();
}

std::string Host::TranslatePluralToString(const char* context, const char* msg, const char* disambiguation, int count)
{
    return std::string(msg ? msg : "");
}

s32 Host::Internal::GetTranslatedStringImpl(
    const std::string_view context, const std::string_view msg, char* tbuf, size_t tbuf_space)
{
    if (msg.size() > tbuf_space)
        return -1;
    else if (msg.empty())
        return 0;
    std::memcpy(tbuf, msg.data(), msg.size());
    return static_cast<s32>(msg.size());
}

static WindowInfo MakeOpenEmuWindowInfo()
{
    WindowInfo wi;
    wi.type = WindowInfo::Type::MacOS;
    wi.surface_width = OE_PS2_WIDTH;
    wi.surface_height = OE_PS2_HEIGHT;
    wi.surface_scale = 1.0f;
    wi.surface_refresh_rate = 60.0f;
    wi.window_handle = nullptr;
    return wi;
}

std::optional<WindowInfo> Host::GetTopLevelWindowInfo()
{
    return MakeOpenEmuWindowInfo();
}

std::optional<WindowInfo> Host::AcquireRenderWindow(bool recreate_window)
{
    return MakeOpenEmuWindowInfo();
}

void Host::ReleaseRenderWindow() {}
void Host::BeginPresentFrame() {}
void Host::RequestResizeHostDisplay(s32 width, s32 height) {}

void Host::OnInputDeviceConnected(const std::string_view identifier, const std::string_view device_name) {}
void Host::OnInputDeviceDisconnected(const InputBindingKey key, const std::string_view identifier) {}
void Host::SetMouseMode(bool relative_mode, bool hide_cursor) {}

void Host::OnVMStarting() {}
void Host::OnVMStarted() {}
void Host::OnVMDestroyed() {}
void Host::OnVMPaused() {}
void Host::OnVMResumed() {}
void Host::OnGameChanged(const std::string& title, const std::string& elf_override, const std::string& disc_path,
    const std::string& disc_serial, u32 disc_crc, u32 current_crc)
{
    NSLog(@"[PCSX2] Game changed: %s (%s)", title.c_str(), disc_serial.c_str());
}
void Host::OnPerformanceMetricsUpdated() {}
void Host::OnSaveStateLoading(const std::string_view filename) {}
void Host::OnSaveStateLoaded(const std::string_view filename, bool was_successful) {}
void Host::OnSaveStateSaved(const std::string_view filename) {}

void Host::RunOnCPUThread(std::function<void()> function, bool block)
{
    if (!function)
        return;

    if (std::this_thread::get_id() == s_cpu_thread_id || !s_cpu_thread_running.load())
    {
        function();
        return;
    }

    if (block)
    {
        std::mutex done_mtx;
        std::condition_variable done_cv;
        bool done = false;
        {
            std::lock_guard<std::mutex> lock(s_cpu_queue_mutex);
            s_cpu_queue.push_back([&]() {
                function();
                std::lock_guard<std::mutex> dl(done_mtx);
                done = true;
                done_cv.notify_one();
            });
        }
        std::unique_lock<std::mutex> dl(done_mtx);
        done_cv.wait(dl, [&]() { return done || !s_cpu_thread_running.load(); });
    }
    else
    {
        std::lock_guard<std::mutex> lock(s_cpu_queue_mutex);
        s_cpu_queue.push_back(std::move(function));
    }
}

void Host::RefreshGameListAsync(bool invalidate_cache) {}
void Host::CancelGameListRefresh() {}
bool Host::IsFullscreen() { return false; }
void Host::SetFullscreen(bool enabled) {}
void Host::OnCaptureStarted(const std::string& filename) {}
void Host::OnCaptureStopped() {}
void Host::RequestExitApplication(bool allow_confirm) {}
void Host::RequestExitBigPicture() {}

void Host::RequestVMShutdown(bool allow_confirm, bool allow_save_state, bool default_save_state)
{
    VMManager::SetState(VMState::Stopping);
}

void Host::OnAchievementsLoginSuccess(const char* username, u32 points, u32 sc_points, u32 unread_messages) {}
void Host::OnAchievementsLoginRequested(Achievements::LoginRequestReason reason) {}
void Host::OnAchievementsHardcoreModeChanged(bool enabled) {}
void Host::OnAchievementsRefreshed() {}
void Host::OnCoverDownloaderOpenRequested() {}
void Host::OnCreateMemoryCardOpenRequested() {}
bool Host::InBatchMode() { return false; }
bool Host::InNoGUIMode() { return true; }
bool Host::ShouldPreferHostFileSelector() { return false; }
void Host::OpenHostFileSelectorAsync(std::string_view title, bool select_directory, FileSelectorCallback callback,
    FileSelectorFilters filters, std::string_view initial_directory)
{
    if (callback)
        callback(std::string());
}

std::optional<u32> InputManager::ConvertHostKeyboardStringToCode(const std::string_view str) { return std::nullopt; }
std::optional<std::string> InputManager::ConvertHostKeyboardCodeToString(u32 code) { return std::nullopt; }
const char* InputManager::ConvertHostKeyboardCodeToIcon(u32 code) { return nullptr; }

BEGIN_HOTKEY_LIST(g_host_hotkeys)
END_HOTKEY_LIST()

// ============================================================================
// Button Mapping: OEPS2Button -> PadDualshock2::Inputs
// ============================================================================

static int MapOEPS2ButtonToPCSX2(OEPS2Button button)
{
    switch (button)
    {
        case OEPS2ButtonUp:           return PadDualshock2::PAD_UP;
        case OEPS2ButtonDown:         return PadDualshock2::PAD_DOWN;
        case OEPS2ButtonLeft:         return PadDualshock2::PAD_LEFT;
        case OEPS2ButtonRight:        return PadDualshock2::PAD_RIGHT;
        case OEPS2ButtonTriangle:     return PadDualshock2::PAD_TRIANGLE;
        case OEPS2ButtonCircle:       return PadDualshock2::PAD_CIRCLE;
        case OEPS2ButtonCross:        return PadDualshock2::PAD_CROSS;
        case OEPS2ButtonSquare:       return PadDualshock2::PAD_SQUARE;
        case OEPS2ButtonL1:           return PadDualshock2::PAD_L1;
        case OEPS2ButtonL2:           return PadDualshock2::PAD_L2;
        case OEPS2ButtonL3:           return PadDualshock2::PAD_L3;
        case OEPS2ButtonR1:           return PadDualshock2::PAD_R1;
        case OEPS2ButtonR2:           return PadDualshock2::PAD_R2;
        case OEPS2ButtonR3:           return PadDualshock2::PAD_R3;
        case OEPS2ButtonStart:        return PadDualshock2::PAD_START;
        case OEPS2ButtonSelect:       return PadDualshock2::PAD_SELECT;
        case OEPS2ButtonAnalogMode:   return PadDualshock2::PAD_ANALOG;
        case OEPS2LeftAnalogUp:       return PadDualshock2::PAD_L_UP;
        case OEPS2LeftAnalogDown:     return PadDualshock2::PAD_L_DOWN;
        case OEPS2LeftAnalogLeft:     return PadDualshock2::PAD_L_LEFT;
        case OEPS2LeftAnalogRight:    return PadDualshock2::PAD_L_RIGHT;
        case OEPS2RightAnalogUp:      return PadDualshock2::PAD_R_UP;
        case OEPS2RightAnalogDown:    return PadDualshock2::PAD_R_DOWN;
        case OEPS2RightAnalogLeft:    return PadDualshock2::PAD_R_LEFT;
        case OEPS2RightAnalogRight:   return PadDualshock2::PAD_R_RIGHT;
        default:                      return -1;
    }
}

// ============================================================================
// PCSX2GameCore Implementation
// ============================================================================

@implementation PCSX2GameCore
{
    NSString* _romPath;
    id<MTLDevice> _metalDevice;
    id<MTLTexture> _metalTexture;
    std::thread _cpuThread;
    std::atomic<bool> _shouldStop;
    std::atomic<bool> _isInitialized;
}

- (instancetype)init
{
    if ((self = [super init]))
    {
        _shouldStop.store(false);
        _isInitialized.store(false);
        s_current_core = self;
    }
    return self;
}

- (void)dealloc
{
    if (s_current_core == self)
        s_current_core = nil;
}

#pragma mark - Execution

- (BOOL)loadFileAtPath:(NSString *)path error:(NSError **)error
{
    _romPath = [path copy];
    NSLog(@"[PCSX2] loadFileAtPath: %@", _romPath);
    return YES;
}

- (void)configurePCSX2Settings
{
    NSBundle* coreBundle = [NSBundle bundleForClass:[self class]];
    NSString* resourcesPath = [coreBundle resourcePath] ?: @"";
    NSString* openEmuBaseDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/OpenEmu"];
    NSString* supportDir = self.supportDirectoryPath ?: [openEmuBaseDir stringByAppendingPathComponent:@"PCSX2"];
    NSString* batteryDir = self.batterySavesDirectoryPath ?: [supportDir stringByAppendingPathComponent:@"Battery Saves"];
    NSString* biosDir = self.biosDirectoryPath ?: [openEmuBaseDir stringByAppendingPathComponent:@"BIOS"];

    NSFileManager* fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:supportDir withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtPath:batteryDir withIntermediateDirectories:YES attributes:nil error:nil];

    // Check if OpenEmu BIOS directory has a PS2 BIOS; if not, check PCSX2's standard bios dir
    BOOL hasPS2Bios = NO;
    for (NSString* item in [fm contentsOfDirectoryAtPath:biosDir error:nil])
    {
        NSString* lower = item.lowercaseString;
        if ([lower containsString:@"scph"] || [lower containsString:@"ps2"])
        {
            hasPS2Bios = YES;
            break;
        }
    }
    if (!hasPS2Bios)
    {
        NSString* fallbackBios = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PCSX2/bios"];
        if ([fm fileExistsAtPath:fallbackBios])
            biosDir = fallbackBios;
    }

    EmuFolders::AppRoot = std::string(resourcesPath.fileSystemRepresentation);
    EmuFolders::Resources = std::string(resourcesPath.fileSystemRepresentation);
    EmuFolders::DataRoot = std::string(supportDir.fileSystemRepresentation);
    EmuFolders::Bios = std::string(biosDir.fileSystemRepresentation);
    EmuFolders::MemoryCards = std::string(batteryDir.fileSystemRepresentation);
    EmuFolders::Cache = Path::Combine(EmuFolders::DataRoot, "cache");
    EmuFolders::Cheats = Path::Combine(EmuFolders::DataRoot, "cheats");
    EmuFolders::Covers = Path::Combine(EmuFolders::DataRoot, "covers");
    EmuFolders::GameSettings = Path::Combine(EmuFolders::DataRoot, "gamesettings");
    EmuFolders::InputProfiles = Path::Combine(EmuFolders::DataRoot, "inputprofiles");
    EmuFolders::Logs = Path::Combine(EmuFolders::DataRoot, "logs");
    EmuFolders::Patches = Path::Combine(EmuFolders::DataRoot, "patches");
    EmuFolders::Savestates = Path::Combine(EmuFolders::DataRoot, "sstates");
    EmuFolders::Snapshots = Path::Combine(EmuFolders::DataRoot, "snaps");
    EmuFolders::Settings = Path::Combine(EmuFolders::DataRoot, "inis");
    EmuFolders::Textures = Path::Combine(EmuFolders::DataRoot, "textures");
    EmuFolders::Videos = Path::Combine(EmuFolders::DataRoot, "videos");
    EmuFolders::EnsureFoldersExist();

    static std::vector<u8> s_roboto_font_data;
    if (s_roboto_font_data.empty())
    {
        auto opt_font = FileSystem::ReadBinaryFile(Path::Combine(EmuFolders::Resources, "fonts/Roboto-Regular.ttf").c_str());
        if (opt_font.has_value())
            s_roboto_font_data = std::move(*opt_font);
    }
    if (!s_roboto_font_data.empty())
    {
        ImGuiManager::FontInfo fi{};
        fi.data = s_roboto_font_data;
        fi.face_name = nullptr;
        fi.is_emoji_font = false;
        ImGuiManager::SetFonts({fi});
    }

    MemorySettingsInterface& si = s_settings_interface;
    Host::Internal::SetBaseSettingsLayer(&si);
    VMManager::SetDefaultSettings(si, true, true, true, true, true);

    // Force native Metal 2 hardware renderer, 2x internal resolution, ARM64 JIT, and Null audio backend (routed to OpenEmu OERingBuffer)
    si.SetIntValue("EmuCore/GS", "Renderer", static_cast<int>(GSRendererType::Metal));
    si.SetFloatValue("EmuCore/GS", "upscale_multiplier", 2.0f);
    si.SetBoolValue("EmuCore/GS", "VsyncEnable", false);
    si.SetIntValue("EmuCore/GS", "AspectRatio", static_cast<int>(AspectRatioType::R4_3));
    si.SetBoolValue("EmuCore/GS", "OsdShowMessages", false);
    si.SetStringValue("SPU2/Output", "BackendName", "Null");
    si.SetBoolValue("EmuCore", "EnableFastBoot", true);
    si.SetBoolValue("EmuCore", "EnableFastBootFastForward", false);

    // Configure DualShock 2 on Port 1 & Port 2
    si.SetStringValue("Pad1", "Type", "DualShock2");
    si.SetStringValue("Pad2", "Type", "DualShock2");

    // Folders
    si.SetStringValue("Folders", "Bios", EmuFolders::Bios.c_str());
    si.SetStringValue("Folders", "MemoryCards", EmuFolders::MemoryCards.c_str());
    si.SetStringValue("Folders", "Cache", EmuFolders::Cache.c_str());

    VMManager::Internal::LoadStartupSettings();
}

- (void)startEmulation
{
    if (!_isInitialized.load())
    {
        [self configurePCSX2Settings];

        if (_metalDevice && _metalTexture)
        {
            PCSX2_SetExternalMetalTarget(
                (__bridge void*)_metalDevice,
                (__bridge void*)_metalTexture,
                OEWillPresentCallback,
                OEDidPresentCallback,
                (__bridge void*)self);
        }

        PCSX2_SetOpenEmuAudioCallback(OEAudioCallback, (__bridge void*)self);

        _shouldStop.store(false);
        std::string romPathStr = (_romPath && _romPath.length > 0) ? std::string(_romPath.fileSystemRepresentation) : std::string();

        _cpuThread = std::thread([self, romPathStr]() {
            @autoreleasepool {
                s_cpu_thread_id = std::this_thread::get_id();
                s_cpu_thread_running.store(true);

                const char* hw_error = nullptr;
                if (!VMManager::PerformEarlyHardwareChecks(&hw_error))
                {
                    NSLog(@"[PCSX2] Hardware check failed: %s", hw_error ? hw_error : "unknown");
                    s_cpu_thread_running.store(false);
                    return;
                }

                if (!VMManager::Internal::CPUThreadInitialize())
                {
                    NSLog(@"[PCSX2] VMManager::Internal::CPUThreadInitialize failed");
                    s_cpu_thread_running.store(false);
                    return;
                }

                VMManager::ApplySettings();

                VMBootParameters params;
                params.filename = romPathStr;
                params.fast_boot = !romPathStr.empty();

                Error boot_error;
                if (VMManager::Initialize(params, &boot_error) != VMBootResult::StartupSuccess)
                {
                    NSLog(@"[PCSX2] VMManager::Initialize failed: %s", boot_error.GetDescription().c_str());
                    VMManager::Internal::CPUThreadShutdown();
                    s_cpu_thread_running.store(false);
                    return;
                }

                _isInitialized.store(true);
                VMManager::SetState(VMState::Running);

                while (!_shouldStop.load())
                {
                    DrainCPUQueue();
                    const VMState state = VMManager::GetState();
                    if (state == VMState::Running)
                    {
                        VMManager::Execute();
                    }
                    else if (state == VMState::Paused)
                    {
                        VMManager::IdlePollUpdate();
                        std::this_thread::sleep_for(std::chrono::milliseconds(8));
                    }
                    else if (state == VMState::Stopping || state == VMState::Shutdown)
                    {
                        break;
                    }
                }

                DrainCPUQueue();
                VMManager::Shutdown(false);
                VMManager::Internal::CPUThreadShutdown();
                _isInitialized.store(false);
                s_cpu_thread_running.store(false);
            }
        });
    }

    [super startEmulation];
    [self.renderDelegate suspendFPSLimiting];
}

- (void)executeFrame
{
    // PCSX2 runs on its dedicated ARM64 EE/MTGS threads and presents directly via Metal.
    usleep(16000);
}

- (void)resetEmulation
{
    Host::RunOnCPUThread([]() {
        if (VMManager::HasValidVM())
            VMManager::Reset();
    }, false);
}

- (void)setPauseEmulation:(BOOL)flag
{
    [super setPauseEmulation:flag];
    Host::RunOnCPUThread([flag]() {
        if (VMManager::HasValidVM())
            VMManager::SetPaused(flag ? true : false);
    }, false);
}

- (void)stopEmulation
{
    _shouldStop.store(true);
    if (VMManager::HasValidVM())
        VMManager::SetState(VMState::Stopping);

    if (_cpuThread.joinable())
        _cpuThread.join();

    PCSX2_SetExternalMetalTarget(nullptr, nullptr, nullptr, nullptr, nullptr);
    PCSX2_SetOpenEmuAudioCallback(nullptr, nullptr);

    [super stopEmulation];
}

#pragma mark - Video (100% Native Metal 2)

- (OEGameCoreRendering)gameCoreRendering
{
    return OEGameCoreRenderingMetal2;
}

- (uint32_t)pixelFormat
{
    return OEPixelFormat_BGRA;
}

- (uint32_t)pixelType
{
    return OEPixelType_UNSIGNED_INT_8_8_8_8_REV;
}

- (void)createMetalTextureWithDevice:(id<MTLDevice>)device
{
    _metalDevice = device;

    MTLTextureDescriptor* desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:OE_PS2_WIDTH
                                                                                   height:OE_PS2_HEIGHT
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModePrivate;
    _metalTexture = [device newTextureWithDescriptor:desc];

    PCSX2_SetExternalMetalTarget(
        (__bridge void*)_metalDevice,
        (__bridge void*)_metalTexture,
        OEWillPresentCallback,
        OEDidPresentCallback,
        (__bridge void*)self);
}

- (id)sourceTexture
{
    return _metalTexture;
}

- (id<MTLTexture>)metalTexture
{
    return _metalTexture;
}

- (id<MTLDevice>)metalDevice
{
    return _metalDevice;
}

- (OEIntSize)bufferSize
{
    return OEIntSizeMake(OE_PS2_WIDTH, OE_PS2_HEIGHT);
}

- (OEIntSize)aspectSize
{
    return OEIntSizeMake(4, 3);
}

- (NSTimeInterval)frameInterval
{
    return 60.0;
}

#pragma mark - Audio

- (NSUInteger)channelCount
{
    return 2;
}

- (double)audioSampleRate
{
    return 48000.0;
}

- (NSUInteger)audioBitDepth
{
    return 16;
}

#pragma mark - Save States

- (void)saveStateToFileAtPath:(NSString *)fileName completionHandler:(void (^)(BOOL, NSError * _Nullable))block
{
    std::string path(fileName.fileSystemRepresentation);
    void (^blockCopy)(BOOL, NSError*) = [block copy];
    Host::RunOnCPUThread([path, blockCopy]() {
        if (!VMManager::HasValidVM())
        {
            blockCopy(NO, nil);
            return;
        }
        std::string err;
        VMManager::SaveState(path.c_str(), false, false, [&err](const std::string& e) { err = e; });
        VMManager::WaitForSaveStateFlush();
        blockCopy(err.empty() ? YES : NO, nil);
    }, true);
}

- (void)loadStateFromFileAtPath:(NSString *)fileName completionHandler:(void (^)(BOOL, NSError * _Nullable))block
{
    std::string path(fileName.fileSystemRepresentation);
    void (^blockCopy)(BOOL, NSError*) = [block copy];
    Host::RunOnCPUThread([path, blockCopy]() {
        if (!VMManager::HasValidVM())
        {
            blockCopy(NO, nil);
            return;
        }
        Error error;
        bool ok = VMManager::LoadState(path.c_str(), &error);
        blockCopy(ok ? YES : NO, nil);
    }, true);
}

#pragma mark - Input (DualShock 2)

- (oneway void)didPushPS2Button:(OEPS2Button)button forPlayer:(NSUInteger)player
{
    int bind = MapOEPS2ButtonToPCSX2(button);
    if (bind >= 0 && player >= 1 && player <= 2)
        Pad::SetControllerState(static_cast<u32>(player - 1), static_cast<u32>(bind), 1.0f);
}

- (oneway void)didReleasePS2Button:(OEPS2Button)button forPlayer:(NSUInteger)player
{
    int bind = MapOEPS2ButtonToPCSX2(button);
    if (bind >= 0 && player >= 1 && player <= 2)
        Pad::SetControllerState(static_cast<u32>(player - 1), static_cast<u32>(bind), 0.0f);
}

- (oneway void)didMovePS2JoystickDirection:(OEPS2Button)button withValue:(CGFloat)value forPlayer:(NSUInteger)player
{
    int bind = MapOEPS2ButtonToPCSX2(button);
    if (bind >= 0 && player >= 1 && player <= 2)
        Pad::SetControllerState(static_cast<u32>(player - 1), static_cast<u32>(bind), static_cast<float>(value));
}

@end
