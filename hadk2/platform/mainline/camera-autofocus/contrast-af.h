/* SPDX-License-Identifier: LGPL-2.1-or-later */
#pragma once

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <linux/dma-buf.h>
#include <mutex>
#include <sys/ioctl.h>
#include <vector>

#include <libcamera/control_ids.h>
#include <libcamera/formats.h>
#include "libcamera/internal/camera_lens.h"
#include "libcamera/internal/mapped_framebuffer.h"

namespace libcamera {

/* Contrast AF for the native GT9764 path. LensPosition is explicitly
 * uncalibrated: 64 DAC counts per approximate dioptre. A successful state
 * requires measured contrast and a confirming frame after returning to the
 * best position. Flat scenes and driver/read failures never report success.
 */
class MarbleContrastAf
{
public:
 void init(CameraLens *lens, const Rectangle &active)
 {
  lens_ = lens; active_ = active;
  if (lens_) lens_->close();
 }

 int start()
 {
  if (!lens_) return 0;
  std::lock_guard<std::mutex> guard(mutex_);
  const int ret = lens_->open();
  if (ret < 0) return ret;
  applied_ = -1; lastFrame_ = 0;
  /* A previous lens position is a search seed, not a measurement of a
   * newly opened stream. Recheck the scene after sensor/ISP startup. */
  validFocus_ = false; warming_ = true; warmScore_ = -1; warmFrames_ = 0;
  target_ = lastGoodDac_;
  std::fprintf(stderr, "marble_af=power|state=streaming|lens_fd=open\n");
  return 0;
 }

 void stop()
 {
  if (!lens_) return;
  std::lock_guard<std::mutex> guard(mutex_);
  scanning_ = false; locked_ = false; validFocus_ = false;
  mode_ = controls::AfModeManual; lastTrigger_ = -1;
  state_ = controls::AfStateIdle; applied_ = -1;
  lens_->close();
  std::fprintf(stderr, "marble_af=power|state=idle|lens_fd=closed\n");
 }

 void addControls(ControlInfoMap *info)
 {
  if (!lens_) return;
  ControlInfoMap::Map map;
  for (const auto &[id, value] : *info) map.emplace(id, value);
  map.emplace(&controls::AfMode, ControlInfo(controls::AfModeValues));
  map.emplace(&controls::AfTrigger, ControlInfo(controls::AfTriggerValues));
  map.emplace(&controls::AfWindows, ControlInfo(Rectangle{}, active_));
  map.emplace(&controls::LensPosition, ControlInfo(0.0f, 1023.0f / 64.0f, 8.0f));
  *info = ControlInfoMap(std::move(map), controls::controls);
 }

 void queue(const ControlList &request)
 {
  if (!lens_) return;
  std::lock_guard<std::mutex> guard(mutex_);
  const int mode = request.get(controls::AfMode).value_or(mode_);
  const auto windows = request.get(controls::AfWindows);
  bool regionChanged = false;
  if (windows && !windows->empty() && windows->front() != region_) {
   region_ = windows->front(); regionChanged = true;
   /* A confirmed score from another crop does not validate the new ROI. */
   validFocus_ = false;
   std::fprintf(stderr, "marble_af=region|scan=%u|rectangle=%d,%d,%u,%u\n", scanId_, region_.x, region_.y, region_.width, region_.height);
  }
  const int requestedTrigger = request.get(controls::AfTrigger).value_or(-1);
  const int trigger = requestedTrigger == lastTrigger_ ? -1 : requestedTrigger;
  lastTrigger_ = requestedTrigger;
  const bool enteringContinuous = mode != mode_ && mode == controls::AfModeContinuous;
  if (mode != mode_) {
   /* Camera1 can deliver START in the preceding continuous request, then
    * switch the repeating request to AUTO. Preserve that real trigger.
    */
   const bool carryScan = mode == controls::AfModeAuto && locked_ && !regionChanged;
   const bool carryFocus = mode == controls::AfModeContinuous && !scanning_ && validFocus_;
   const int previous = mode_;
   mode_ = mode;
   if (carryFocus) { locked_ = false; badFrames_ = 0; state_ = controls::AfStateFocused; }
   else if (!carryScan) {
    locked_ = false; scanning_ = false; state_ = controls::AfStateIdle;
   }
   std::fprintf(stderr, "marble_af=mode|from=%d|to=%d|carry_scan=%d|carry_focus=%d\n", previous, mode_, carryScan, carryFocus);
  }
  if (trigger == controls::AfTriggerCancel) {
   locked_ = false; scanning_ = false; state_ = controls::AfStateIdle;
   if (mode_ == controls::AfModeContinuous) {
    if (validFocus_) state_ = controls::AfStateFocused;
    else begin();
   }
  } else if (trigger == controls::AfTriggerStart && mode_ != controls::AfModeManual) {
   locked_ = true;
   if (mode_ == controls::AfModeContinuous && !regionChanged && scanning_ &&
       now() - scanStarted_ <= 1500000000LL) {
    /* A shutter lock on the current AF window needs the result of the
     * running scan. Preserve its samples, deadline and final verification. */
    std::fprintf(stderr, "marble_af=lock-pending|scan=%u|positions=%zu\n", scanId_, index_);
   } else if (mode_ == controls::AfModeContinuous && validFocus_ && !scanning_) {
    state_ = controls::AfStateFocused;
    std::fprintf(stderr, "marble_af=locked|scan=%u|dac=%d|reason=confirmed-continuous-focus\n", scanId_, applied_);
   } else begin();
  } else if (regionChanged && scanning_) {
   /* Never combine samples taken on different windows. */
   begin();
  } else if ((regionChanged || (enteringContinuous && !validFocus_)) &&
             mode_ == controls::AfModeContinuous && !locked_) {
   begin();
  }
  if (mode_ == controls::AfModeManual) {
   scanning_ = false; state_ = controls::AfStateIdle; locked_ = false;
   if (auto position = request.get(controls::LensPosition)) {
    const int manual = std::clamp(int(std::lround(*position * 64.0f)), 0, 1023);
    if (manual != target_) validFocus_ = false;
    target_ = manual;
   }
  }
  if (target_ != applied_) {
   const int travel = applied_ < 0 ? 1024 : std::abs(applied_ - target_);
   if (lens_->setFocusPosition(target_)) {
    scanning_ = false; validFocus_ = false; state_ = controls::AfStateFailed;
    scanEnded_ = now();
    std::fprintf(stderr, "marble_af=failed|reason=lens-control|dac=%d\n", target_);
    return;
   }
   applied_ = target_; moved_ = now(); samples_ = 0; scoreSum_ = 0;
   warmScore_ = -1; warmFrames_ = 0;
   /* Gate on sensor time, not the time an ISP buffer happens to return. */
   settleNs_ = travel > 320 ? 95000000 : travel > 80 ? 60000000 : 45000000;
   if (phase_ == 2) settleNs_ = std::max<int64_t>(settleNs_, 65000000);
   std::fprintf(stderr, "marble_af=moved|dac=%d|scan=%u\n", applied_, scanId_);
  }
 }

 void complete(const StreamConfiguration &config, FrameBuffer *frame, ControlList *metadata)
 {
  if (!lens_) return;
  std::lock_guard<std::mutex> guard(mutex_);
  const auto timestamp = metadata->get(controls::SensorTimestamp);
  double measured = -1;
  if (applied_ == target_ && timestamp && *timestamp >= moved_ + settleNs_ &&
      *timestamp > lastFrame_) {
   lastFrame_ = *timestamp;
   const double value = measure(config, frame);
   measured = value;
   if (std::isfinite(value) && value >= 0) {
    if (scanning_) {
     if (settledInput(value)) accept(value);
    }
    else if (mode_ == controls::AfModeContinuous && !locked_ && state_ == controls::AfStateFocused) {
     badFrames_ = value < bestScore_ * 0.65 ? badFrames_ + 1 : 0;
     if (badFrames_ >= 8 && now() - scanEnded_ > 3000000000LL) begin();
    } else if (mode_ == controls::AfModeContinuous && !locked_ && state_ == controls::AfStateFailed) {
     goodFrames_ = value > 0.001 ? goodFrames_ + 1 : 0;
     if (goodFrames_ >= 4 && now() - scanEnded_ > 1000000000LL) begin();
    }
   }
  }
  if (scanning_ && (now() - scanStarted_ > 3000000000LL ||
                    (target_ == applied_ && now() - moved_ > 900000000LL))) {
   scanning_ = false; validFocus_ = false; state_ = controls::AfStateFailed;
   scanEnded_ = now(); target_ = lastGoodDac_;
   std::fprintf(stderr, "marble_af=failed|reason=sample-timeout|scan=%u\n", scanId_);
  }
  if (scanning_ && now() - moved_ > 1000000000LL && now() - lastDiagnostic_ > 1000000000LL) {
   lastDiagnostic_ = now();
   std::fprintf(stderr, "marble_af=waiting|scan=%u|target=%d|applied=%d|frame_ns=%lld|moved_ns=%lld|score=%.6f|samples=%u\n",
    scanId_, target_, applied_, static_cast<long long>(timestamp.value_or(0)), static_cast<long long>(moved_), measured, samples_);
  }
  metadata->set(controls::LensPosition, float(std::max(applied_, 0)) / 64.0f);
  metadata->set(controls::AfState, state_);
  metadata->set(controls::AfPauseState, locked_ && !scanning_
    ? controls::AfPauseStatePaused : controls::AfPauseStateRunning);
 }

private:
 static int64_t now()
 {
  return std::chrono::duration_cast<std::chrono::nanoseconds>(
   std::chrono::steady_clock::now().time_since_epoch()).count();
 }

 /* Start at the previous confirmed position and expand only if needed.
  * Survey the rest of the range if the local samples have no clear peak. */
 void begin()
 {
  const int anchor = lastGoodDac_;
  points_.clear();
  addPoint(anchor);
  addPoint(anchor + 160);
  addPoint(anchor - 160);
  index_ = 0; phase_ = 0; bestScore_ = 0; minScore_ = 1e100;
  bestDac_ = anchor;
  scanning_ = true; validFocus_ = false; state_ = controls::AfStateScanning; ++scanId_;
  target_ = points_[0]; samples_ = 0; scoreSum_ = 0; badFrames_ = 0; goodFrames_ = 0;
  scanStarted_ = now();
  /* A restart on the same DAC must still respect any outstanding lens
   * settling time and reject frames exposed before this request. */
  if (target_ == applied_) {
   settleNs_ = std::max<int64_t>(0, moved_ + settleNs_ - scanStarted_);
   moved_ = scanStarted_;
  }
  warmScore_ = -1; warmFrames_ = 0;
  std::fprintf(stderr, "marble_af=scan-start|scan=%u|mode=%d|locked=%d|region=%d,%d,%u,%u|seed=%d\n",
   scanId_, mode_, locked_, region_.x, region_.y, region_.width, region_.height, anchor);
 }

 /* On stream restart a single exposure transient can dominate the whole
  * scan. Hold the seed while comparing consecutive, distinct sensor frames.
  * Only the newer value can enter the search. The existing timeouts still
  * apply if exposure never settles. Never loosen final confirmation. */
 bool settledInput(double value)
 {
  if (!warming_) return true;
  ++warmFrames_;
  const double prev = warmScore_;
  warmScore_ = value;
  if (prev < 0) return false;
  const bool stable = std::min(prev, value) > 0.00008 &&
                      std::max(prev, value) <= 2.0 * std::min(prev, value);
  /* A uniformly dark subject must still be able to leave the seed. */
  if (!stable && !(warmFrames_ >= 4 && std::max(prev, value) <= 0.00008))
   return false;
  warming_ = false;
  std::fprintf(stderr, "marble_af=settled|scan=%u|frames=%u\n", scanId_, warmFrames_);
  return true;
 }

 void addPoint(int candidate)
 {
  const int point = std::clamp(candidate, 0, 1023);
  if (std::find(points_.begin(), points_.end(), point) == points_.end())
   points_.push_back(point);
 }

 bool peak() const
 {
  return bestScore_ > 0.001 && bestScore_ > minScore_ * 1.04;
 }

 void refine()
 {
  phase_ = 1;
  /* Reuse the measured winner. Do not drive the lens back to re-sample
   * it until confirmation. Include the physical end stops. */
  addPoint(bestDac_ - 64);
  addPoint(bestDac_ + 64);
 }

 void accept(double value)
 {
  if (phase_ == 2) {
   if (value < bestScore_ * 0.82) confirmOk_ = false;
   scoreSum_ += value;
   if (++samples_ < 2) return;
   value = scoreSum_ / samples_;
  }
  std::fprintf(stderr, "marble_af=sample|scan=%u|dac=%d|contrast=%.6f|phase=%d\n", scanId_, applied_, value, phase_);
  if (phase_ == 2) {
   const bool confident = peak() && confirmOk_ && value >= bestScore_ * 0.82;
   validFocus_ = confident;
   state_ = confident ? controls::AfStateFocused : controls::AfStateFailed;
   scanning_ = false; scanEnded_ = now();
   if (confident) {
    lastGoodDac_ = applied_;
    bestScore_ = value;
   } else target_ = lastGoodDac_;
   std::fprintf(stderr, "marble_af=complete|scan=%u|focused=%d|dac=%d|contrast=%.6f|peak=%.6f|min=%.6f|ms=%lld|positions=%zu\n",
    scanId_, confident, applied_, value, bestPeak_, minScore_,
    static_cast<long long>((scanEnded_ - scanStarted_) / 1000000LL), points_.size());
   return;
  }
  if (value > 0.00008) minScore_ = std::min(minScore_, value);
  if (value > bestScore_) { bestScore_ = value; bestDac_ = applied_; }
  ++index_;
  if (phase_ == 0 && index_ == points_.size()) {
   const int lo = *std::min_element(points_.begin(), points_.end());
   const int hi = *std::max_element(points_.begin(), points_.end());
   if (peak()) {
    if (bestDac_ == hi && hi < 1023) addPoint(hi + 160);
    else if (bestDac_ == lo && lo > 0) addPoint(lo - 160);
   } else {
    /* A far subject can look flat near a macro focus setting. */
    if (lo > 0) addPoint(lo - 160);
    if (hi < 1023) addPoint(hi + 160);
   }
   if (index_ == points_.size() && bestScore_ > 0.001) refine();
  }
  if (phase_ == 1 && index_ == points_.size()) {
   /* One half-step on both sides of the best measured point. */
   phase_ = 3;
   addPoint(bestDac_ - 32);
   addPoint(bestDac_ + 32);
  }
  if (index_ < points_.size()) {
   target_ = points_[index_];
   return;
  }
  phase_ = 2;
  bestPeak_ = bestScore_;
  target_ = peak() ? bestDac_ : lastGoodDac_;
  samples_ = 0; scoreSum_ = 0; confirmOk_ = true;
  if (target_ == applied_) {
   moved_ = now(); settleNs_ = 0;
  }
 }

 double measure(const StreamConfiguration &config, FrameBuffer *frame)
 {
  if ((config.pixelFormat != formats::NV12 && config.pixelFormat != formats::NV21) || frame->planes().empty()) return -1;
  const int w = config.size.width, h = config.size.height, stride = config.stride;
  if (w < 32 || h < 32 || stride < w || active_.isNull()) return -1;
  MappedFrameBuffer mapped(frame, MappedFrameBuffer::MapFlag::Read);
  if (!mapped.isValid() || mapped.planes().empty() || mapped.planes()[0].size() < size_t(stride) * h) return -1;
  const int fd = frame->planes()[0].fd.get();
  dma_buf_sync sync{ DMA_BUF_SYNC_START | DMA_BUF_SYNC_READ };
  int rc;
  do { rc = ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync); } while (rc < 0 && errno == EINTR);
  if (rc < 0 && errno != ENOTTY) return -1;
  int x0 = w / 3, x1 = w * 2 / 3, y0 = h / 3, y1 = h * 2 / 3;
  if (!region_.isNull()) {
   x0 = (region_.x - active_.x) * w / int(active_.width);
   y0 = (region_.y - active_.y) * h / int(active_.height);
   x1 = x0 + int(region_.width) * w / int(active_.width);
   y1 = y0 + int(region_.height) * h / int(active_.height);
  }
  x0 = std::clamp(x0, 2, w - 10); x1 = std::clamp(x1, x0 + 8, w - 2);
  y0 = std::clamp(y0, 2, h - 10); y1 = std::clamp(y1, y0 + 8, h - 2);
  const uint8_t *pixels = mapped.planes()[0].data();
  double energy = 0, sum = 0; unsigned int count = 0;
  for (int y = y0; y < y1; y += 4) for (int x = x0; x < x1; x += 4) {
   const int p = y * stride + x;
   const int dx = int(pixels[p + 2]) - pixels[p - 2];
   const int dy = int(pixels[p + 2 * stride]) - pixels[p - 2 * stride];
   energy += dx * dx + dy * dy; sum += pixels[p]; ++count;
  }
  sync.flags = DMA_BUF_SYNC_END | DMA_BUF_SYNC_READ;
  do { rc = ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync); } while (rc < 0 && errno == EINTR);
  if (rc < 0 && errno != ENOTTY) return -1;
  if (!count || sum < count * 8.0) return 0;
  const double mean = sum / count;
  return energy / count / (mean * mean);
 }

 CameraLens *lens_ = nullptr;
 Rectangle active_, region_;
 std::mutex mutex_;
 int mode_ = controls::AfModeManual, state_ = controls::AfStateIdle, lastTrigger_ = -1;
 int target_ = 512, applied_ = -1, bestDac_ = 512, phase_ = 0;
 bool scanning_ = false, locked_ = false, validFocus_ = false;
 std::vector<int> points_;
 size_t index_ = 0;
 unsigned int scanId_ = 0, samples_ = 0, badFrames_ = 0, goodFrames_ = 0;
 double scoreSum_ = 0, bestScore_ = 0, minScore_ = 0;
 int lastGoodDac_ = 512;
 double bestPeak_ = 0;
 bool confirmOk_ = false;
 bool warming_ = false;
 double warmScore_ = -1;
 unsigned int warmFrames_ = 0;
 int64_t moved_ = 0, scanEnded_ = 0, lastDiagnostic_ = 0;
 int64_t scanStarted_ = 0, settleNs_ = 95000000, lastFrame_ = 0;
};

} /* namespace libcamera */
