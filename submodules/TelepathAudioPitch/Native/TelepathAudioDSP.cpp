#include "TelepathAudioDSP/TelepathAudioDSP.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <new>
#include <vector>

namespace {
constexpr float pi = 3.14159265358979323846f;
constexpr int analysisRate = 8000;
constexpr int historySize = 512;
constexpr int comparisonSize = 128;
constexpr int maximumLag = 134;
constexpr int analysisHop = 40; // 5 ms, independent of device callback boundaries.

// Cumulative mean normalized difference (YIN), de Cheveigne & Kawahara, 2002,
// doi:10.1121/1.1458024. The input is low-pass filtered before decimation.
// No FFT or temporary allocation is needed, and noise/silence do not select notes.
class PitchDetector {
public:
    void reset() {
        history.fill(0);
        position = filled = hop = 0;
        decimationPhase = 0;
        lowpass1 = lowpass2 = previousLowpass = dc = 0;
        frequency = 0;
    }

    void configure(int sampleRate) {
        rate = sampleRate;
        lowpassCoefficient = 1.0f - std::exp(-2.0f * pi * 1800.0f / float(rate));
        dcCoefficient = 1.0f - std::exp(-2.0f * pi * 20.0f / float(rate));
        reset();
    }

    // Returns true only when a new analysis is available.
    bool push(float sample) {
        dc += dcCoefficient * (sample - dc);
        lowpass1 += lowpassCoefficient * (sample - dc - lowpass1);
        lowpass2 += lowpassCoefficient * (lowpass1 - lowpass2);
        decimationPhase += analysisRate;
        bool analyzed = false;
        if (decimationPhase >= rate) {
            decimationPhase -= rate;
            const float fraction = 1.0f - float(decimationPhase) / float(analysisRate);
            history[position] = previousLowpass + fraction * (lowpass2 - previousLowpass);
            position = (position + 1) % historySize;
            filled = std::min(filled + 1, historySize);
            if (++hop >= analysisHop) {
                hop = 0;
                if (filled >= comparisonSize + maximumLag) {
                    frequency = estimate();
                    analyzed = true;
                }
            }
        }
        previousLowpass = lowpass2;
        return analyzed;
    }

    float frequency = 0;

private:
    float estimate() {
        std::array<float, comparisonSize + maximumLag> window;
        const int begin = (position + historySize - int(window.size())) % historySize;
        double energy = 0;
        for (size_t i = 0; i < window.size(); ++i) {
            window[i] = history[(begin + int(i)) % historySize];
            energy += double(window[i]) * window[i];
        }
        if (energy / double(window.size()) < 0.000025) return 0; // RMS < 0.005

        std::array<double, maximumLag + 1> difference{};
        std::array<double, maximumLag + 1> rawDifference{};
        difference[0] = 1;
        double cumulative = 0;
        for (int lag = 1; lag <= maximumLag; ++lag) {
            double sum = 0;
            for (int i = 0; i < comparisonSize; ++i) {
                const double d = window[i] - window[i + lag];
                sum += d * d;
            }
            rawDifference[lag] = sum;
            cumulative += sum;
            difference[lag] = cumulative > 1e-12 ? sum * lag / cumulative : 1;
        }
        for (int lag = 8; lag < maximumLag; ++lag) {
            if (difference[lag] >= 0.15) continue;
            while (lag + 1 < maximumLag && difference[lag + 1] < difference[lag]) ++lag;
            // Normalize for period selection, but interpolate the raw minimum:
            // normalization's slope otherwise biases high voices toward a sharp F0.
            const double left = rawDifference[lag - 1], middle = rawDifference[lag], right = rawDifference[lag + 1];
            const double denominator = left - 2 * middle + right;
            const double offset = denominator > 1e-12 ? std::clamp(0.5 * (left - right) / denominator, -0.5, 0.5) : 0;
            const float result = float(analysisRate / (lag + offset));
            return result >= 60 && result <= 1000 ? result : 0;
        }
        return 0;
    }

    std::array<float, historySize> history{};
    int position = 0, filled = 0, hop = 0, rate = 48000, decimationPhase = 0;
    float lowpass1 = 0, lowpass2 = 0, previousLowpass = 0, dc = 0;
    float lowpassCoefficient = 0, dcCoefficient = 0;
};

bool allowedNote(int midi, int key, int scale) {
    if (scale == 2) return true;
    constexpr unsigned major = (1u << 0) | (1u << 2) | (1u << 4) | (1u << 5) | (1u << 7) | (1u << 9) | (1u << 11);
    constexpr unsigned minor = (1u << 0) | (1u << 2) | (1u << 3) | (1u << 5) | (1u << 7) | (1u << 8) | (1u << 10);
    const int note = ((midi - key) % 12 + 12) % 12;
    return ((scale == 1 ? minor : major) & (1u << note)) != 0;
}

float nearestNote(float midi, int key, int scale, float previous) {
    float closest = 0, distance = std::numeric_limits<float>::max();
    const int center = int(std::floor(midi));
    for (int note = center - 2; note <= center + 3; ++note) {
        if (allowedNote(note, key, scale) && std::abs(float(note) - midi) < distance) {
            closest = float(note);
            distance = std::abs(closest - midi);
        }
    }
    // Do not chatter across a boundary when the singer vibratos around it.
    if (std::isfinite(previous) && allowedNote(int(previous), key, scale)
        && std::abs(previous - midi) <= distance + 0.12f) return previous;
    return closest;
}
} // namespace

struct BGAutoTuneProcessor {
    void reset() {
        if (!active) return;
        detector.reset();
        std::fill(delay.begin(), delay.end(), 0);
        writePosition = 0;
        phase = correction = correctionTarget = wet = 0;
        window = windowTarget = float(rate) * 0.04f;
        selectedNote = std::numeric_limits<float>::quiet_NaN();
        active = false;
    }

    void configure(int newRate, size_t newChannels) {
        if (rate == newRate && channels == newChannels) return;
        rate = newRate;
        channels = newChannels;
        window = windowTarget = float(std::max(64, rate * 40 / 1000));
        ringSize = rate * 120 / 1000 + 4;
        delay.assign(size_t(ringSize) * channels, 0);
        windowCoefficient = 1.0f - std::exp(-1.0f / (0.200f * rate));
        mixCoefficient = 1.0f - std::exp(-1.0f / (0.005f * rate));
        active = true;
        reset();
        detector.configure(rate);
    }

    float read(size_t channel, float offset) const {
        float position = float(writePosition) - offset;
        if (position < 0) position += ringSize;
        // a tiny negative position rounds up to exactly ringSize in float: wrap it, or the read is one frame past the end.
        if (position >= float(ringSize)) position -= ringSize;
        const int lower = int(position);
        const int upper = (lower + 1) % ringSize;
        const float fraction = position - lower;
        return delay[size_t(lower) * channels + channel] * (1 - fraction)
            + delay[size_t(upper) * channels + channel] * fraction;
    }

    PitchDetector detector;
    std::vector<float> delay;
    size_t channels = 0;
    int rate = 0, ringSize = 0, writePosition = 0;
    float window = 0, windowTarget = 0;
    int key = 0, scale = 0, strength = 0, pitch = 0;
    float phase = 0, correction = 0, correctionTarget = 0, wet = 0;
    float retuneCoefficient = 0, windowCoefficient = 0, mixCoefficient = 0;
    float selectedNote = std::numeric_limits<float>::quiet_NaN();
    bool active = false;
};

BGAutoTuneProcessor *BGAutoTuneCreate(void) {
    return new (std::nothrow) BGAutoTuneProcessor();
}
void BGAutoTuneDestroy(BGAutoTuneProcessor *processor) { delete processor; }
void BGAutoTuneReset(BGAutoTuneProcessor *processor) { if (processor) processor->reset(); }

void BGAutoTuneProcess(BGAutoTuneProcessor *processor, int16_t *samples,
    size_t frameCount, size_t channels, int sampleRate,
    int key, int scale, int strength, int pitch) {
    if (!processor || !samples || frameCount == 0 || channels == 0 || channels > 8
        || sampleRate < 8000 || sampleRate > 192000
        || frameCount > std::numeric_limits<size_t>::max() / channels) return;
    strength = std::clamp(strength, 0, 100);
    pitch = std::clamp(pitch, -10, 10);
    if (strength == 0 && pitch == 0) { processor->reset(); return; }
    auto &p = *processor;
    p.configure(sampleRate, channels);
    key = std::clamp(key, 0, 11);
    scale = std::clamp(scale, 0, 2);
    if (key != p.key || scale != p.scale || pitch != p.pitch) {
        p.selectedNote = std::numeric_limits<float>::quiet_NaN();
        p.correctionTarget = 0;
    }
    p.key = key;
    p.scale = scale;
    p.strength = strength;
    // Full strength has a fast musical note lock; lower amounts retain a softer
    // transition. Grain geometry must not share this fast pitch-control clock.
    const float softness = 1.0f - float(strength) / 100.0f;
    const float retuneSeconds = 0.002f + 0.052f * softness * softness;
    p.retuneCoefficient = 1.0f - std::exp(-1.0f / (retuneSeconds * sampleRate));
    p.pitch = pitch;
    p.active = true;
    const float manualSemitones = float(pitch) * 1.2f;

    for (size_t frame = 0; frame < frameCount; ++frame) {
        // Analyze the first microphone channel to avoid cancelling anti-phase
        // stereo inputs. All channels receive exactly the same correction.
        const float input = float(samples[frame * channels]) / 32768.0f;
        if (p.detector.push(input)) {
            if (strength > 0 && p.detector.frequency > 0) {
                // Align the two read taps to whole input periods. A fixed
                // 40-ms spacing can put them out of phase and make modulation
                // sidebands louder than the desired note at large manual shifts.
                const float midi = 69.0f + 12.0f * std::log2(p.detector.frequency / 440.0f) + manualSemitones;
                p.selectedNote = nearestNote(midi, key, scale, p.selectedNote);
                const float period = float(sampleRate) / p.detector.frequency;
                // Use the selected note for the integer grain count. Rounding the
                // moving input frequency made vibrato switch between grain sizes,
                // adding a Doppler pitch movement on top of the desired correction.
                const float referenceFrequency = 440.0f * std::exp2((p.selectedNote - 69.0f - manualSemitones) / 12.0f);
                const float periods = std::max(1.0f, std::round(referenceFrequency * 0.02f));
                p.windowTarget = std::clamp(2.0f * periods * period, 64.0f, float(sampleRate) * 0.06f);
                if (p.wet < 0.01f) p.window = p.windowTarget;
                p.correctionTarget = std::clamp(p.selectedNote - midi, -2.0f, 2.0f) * float(strength) / 100.0f;
                if (std::abs(p.correctionTarget) < 0.02f) p.correctionTarget = 0;
            } else {
                p.correctionTarget = 0;
                p.selectedNote = std::numeric_limits<float>::quiet_NaN();
            }
        }
        p.window += p.windowCoefficient * (p.windowTarget - p.window);
        p.correction += p.retuneCoefficient * (p.correctionTarget - p.correction);
        const float ratio = std::exp2((manualSemitones + p.correction) / 12.0f);
        const float wetTarget = pitch != 0 || std::abs(p.correctionTarget) >= 0.02f ? 1.0f : 0.0f;
        p.wet += p.mixCoefficient * (wetTarget - p.wet);
        const float first = p.phase;
        const float second = first >= 0.5f ? first - 0.5f : first + 0.5f;
        const float weightA = std::sin(pi * first), weightB = std::sin(pi * second);
        const float denominator = weightA + weightB;
        for (size_t channel = 0; channel < channels; ++channel) {
            const size_t index = frame * channels + channel;
            const float dry = samples[index];
            p.delay[size_t(p.writePosition) * channels + channel] = dry;
            const float shifted = (weightA * p.read(channel, first * p.window)
                + weightB * p.read(channel, second * p.window)) / denominator;
            const float output = dry + p.wet * (shifted - dry);
            samples[index] = int16_t(std::lround(std::clamp(output, -32768.0f, 32767.0f)));
        }
        p.writePosition = (p.writePosition + 1) % p.ringSize;
        p.phase += (1.0f - ratio) / float(p.window);
        if (p.phase < 0) p.phase += 1;
        if (p.phase >= 1) p.phase -= 1;
    }
}
