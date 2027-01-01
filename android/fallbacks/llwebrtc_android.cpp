/**
 * @file llwebrtc_android.cpp
 * @brief Android fallback for the llwebrtc interface (indra/llwebrtc/llwebrtc.h).
 *
 * There is no native WebRTC library in the Android build yet, so voice
 * chat is unavailable. This implements the exact llwebrtc interface the
 * viewer already consumes (llvoicewebrtc.cpp) with honest unavailable
 * semantics instead of fake devices or a fake connection:
 *
 *  - init() logs that voice is unavailable through the viewer's own
 *    log callback.
 *  - getDeviceInterface() returns a real device interface (the viewer
 *    dereferences it unconditionally in LLWebRTCVoiceClient::initWebRTC)
 *    that reports zero capture/render devices to its observer and zero
 *    audio levels. No microphone is ever opened.
 *  - newPeerConnection() returns nullptr, which llvoicewebrtc.cpp
 *    already handles: the connection starts shut down in
 *    VOICE_STATE_CLOSED and reports itself gone.
 *  - LLWebRTCVoiceClient::isVoiceWorking() returns false on Android
 *    (see llvoicewebrtc.cpp), so call/voice UI controls that key off it
 *    stay disabled rather than appearing functional.
 *
 * When a real Android WebRTC build lands, delete this file and link
 * indra/llwebrtc/llwebrtc.cpp instead; no viewer code changes needed.
 */

#include "llwebrtc.h"

namespace
{

llwebrtc::LLWebRTCLogCallback* gLogSink = nullptr;
bool gInitialized = false;

class UnavailableDeviceInterface final : public llwebrtc::LLWebRTCDeviceInterface
{
public:
    void setAudioConfig(AudioConfig) override {}
    void refreshDevices() override
    {
        if (mObserver)
        {
            // Honest empty lists: no capture or render device exists
            // behind this fallback.
            mObserver->OnDevicesChanged(llwebrtc::LLWebRTCVoiceDeviceList(),
                                        llwebrtc::LLWebRTCVoiceDeviceList());
        }
    }
    void setCaptureDevice(const std::string&) override {}
    void setRenderDevice(const std::string&) override {}
    void setVoiceEnabled(bool) override {}
    void setStopCaptureOnMute(bool) override {}
    void setDevicesObserver(llwebrtc::LLWebRTCDevicesObserver* observer) override
    {
        mObserver = observer;
    }
    void unsetDevicesObserver(llwebrtc::LLWebRTCDevicesObserver* observer) override
    {
        if (mObserver == observer)
        {
            mObserver = nullptr;
        }
    }
    void setTuningMode(bool) override {}
    float getTuningAudioLevel() override { return 0.0f; }
    float getPeerConnectionAudioLevel() override { return 0.0f; }
    void setMicGain(float) override {}
    void setTuningMicGain(float) override {}
    void setMute(bool, int = 0) override {}

private:
    llwebrtc::LLWebRTCDevicesObserver* mObserver = nullptr;
};

UnavailableDeviceInterface gDeviceInterface;

} // namespace

namespace llwebrtc
{

void init(LLWebRTCLogCallback* logSink)
{
    gLogSink = logSink;
    gInitialized = true;
    if (gLogSink)
    {
        gLogSink->LogMessage(LLWebRTCLogCallback::LOG_LEVEL_WARNING,
                             "llwebrtc: no native WebRTC library on Android; "
                             "voice chat is unavailable");
    }
}

void terminate()
{
    gInitialized = false;
    gLogSink = nullptr;
}

LLWebRTCDeviceInterface* getDeviceInterface()
{
    return gInitialized ? &gDeviceInterface : nullptr;
}

LLWebRTCPeerConnectionInterface* newPeerConnection()
{
    // nullptr is the documented "library not running" result; the
    // viewer's connection state machine treats it as closed.
    return nullptr;
}

void freePeerConnection(LLWebRTCPeerConnectionInterface*)
{
    // No peer connection is ever allocated by this fallback.
}

} // namespace llwebrtc
