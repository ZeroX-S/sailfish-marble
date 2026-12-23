#!/usr/bin/env python3
"""Apply to the reconstructed, pinned Wave11G libcamera source tree."""
import argparse
from pathlib import Path
import shutil

p = argparse.ArgumentParser()
p.add_argument('source', type=Path)
a = p.parse_args()

def replace(path, old, new):
    file = a.source / path
    text = file.read_text()
    assert text.count(old) == 1, (path, old[:70], text.count(old))
    file.write_text(text.replace(old, new))

simple = 'src/libcamera/pipeline/simple/simple.cpp'
replace('include/libcamera/internal/camera_lens.h', '\tint init();\n', '\tint init();\n\tint open();\n\tvoid close();\n')
replace('src/libcamera/camera_lens.cpp', 'int CameraLens::setFocusPosition(int32_t position)\n', '''int CameraLens::open()
{
\treturn subdev_->isOpen() ? 0 : subdev_->open();
}

void CameraLens::close()
{
\tsubdev_->close();
}

int CameraLens::setFocusPosition(int32_t position)
''')
# This file has several guarded sections; require the first inclusion guard
# explicitly so a missing sysroot header cannot silently remove the mapper.
mapper = a.source / 'src/android/mm/generic_camera_buffer.cpp'
text = mapper.read_text()
guard = '#if __has_include(<vndk/hardware_buffer.h>)'
assert text.count(guard) == 5
text = text.replace(guard, '#if defined(__ANDROID__) && !__has_include(<vndk/hardware_buffer.h>)\n#error "Marble Camera3 requires the Android VNDK mapper header"\n#endif\n' + guard, 1)
mapper.write_text(text)
shutil.copyfile(Path(__file__).with_name('contrast-af.h'), a.source / 'src/libcamera/pipeline/simple/contrast-af.h')
replace(simple, '#include <libcamera/control_ids.h>', '#include <libcamera/control_ids.h>\n#include "contrast-af.h"')
replace(simple, '\tRectangle scalerCrop_;', '\tRectangle scalerCrop_;\n\tMarbleContrastAf focus_;')
replace(simple, '\tproperties_ = sensor_->properties();', '''\tproperties_ = sensor_->properties();
\tconst auto active = properties_.get(properties::PixelArrayActiveAreas);
\tif (sensor_->focusLens() && active && !active->empty()) {
\t\tfocus_.init(sensor_->focusLens(), active->front());
\t\tfocus_.addControls(&controlInfo_);
\t}
''')
replace(simple, '\t\treturn data->swIsp_->configure(inputCfg, outputCfgs, configInfo, &data->controlInfo_);', '''\t\tret = data->swIsp_->configure(inputCfg, outputCfgs, configInfo, &data->controlInfo_);
\t\tif (!ret) data->focus_.addControls(&data->controlInfo_);
\t\treturn ret;''')
replace(simple, '''int SimplePipelineHandler::queueRequestDevice(Camera *camera, Request *request)
{
\tSimpleCameraData *data = cameraData(camera);''', '''int SimplePipelineHandler::queueRequestDevice(Camera *camera, Request *request)
{
\tSimpleCameraData *data = cameraData(camera);
\tdata->focus_.queue(request->controls());''')
replace(simple, '\tdata->delayedCtrls_->reset();\n', '''\tdata->delayedCtrls_->reset();
\tret = data->focus_.start();
\tif (ret < 0) {
\t\tstop(camera);
\t\treturn ret;
\t}
''')
replace(simple, '\tdata->conversionBuffers_.clear();\n\n\treleasePipeline(data);', '\tdata->conversionBuffers_.clear();\n\tdata->focus_.stop();\n\n\treleasePipeline(data);')
replace(simple, '''\t/* Complete the buffer and the request. */
\tRequest *request = buffer->request();''', '''\t/* Measure the processed luma before handing the buffer to clients. */
\tRequest *request = buffer->request();
\tfor (const auto &[stream, candidate] : request->buffers()) {
\t\tif (candidate == buffer) {
\t\t\tfocus_.complete(stream->configuration(), buffer, &request->_d()->metadata());
\t\t\tbreak;
\t\t}
\t}
\t/* Complete the buffer and the request. */''')

caps = 'src/android/camera_capabilities.cpp'
replace(caps, '''\tstd::vector<uint8_t> availableAfModes = {
\t\tANDROID_CONTROL_AF_MODE_OFF,
\t};''', '''\tconst bool movableLens = controlsInfo.count(&controls::LensPosition);
\tstd::vector<uint8_t> availableAfModes = { ANDROID_CONTROL_AF_MODE_OFF };
\tif (movableLens) {
\t\tavailableAfModes.insert(availableAfModes.end(), {
\t\t\tANDROID_CONTROL_AF_MODE_AUTO, ANDROID_CONTROL_AF_MODE_MACRO,
\t\t\tANDROID_CONTROL_AF_MODE_CONTINUOUS_VIDEO, ANDROID_CONTROL_AF_MODE_CONTINUOUS_PICTURE });
\t\tavailableRequestKeys_.insert({ ANDROID_CONTROL_AF_REGIONS, ANDROID_LENS_FOCUS_DISTANCE });
\t\tavailableResultKeys_.insert({ ANDROID_CONTROL_AF_REGIONS, ANDROID_LENS_FOCUS_DISTANCE });
\t}
''')
replace(caps, '\t\t0, 0, 0,\n\t};\n\tstaticMetadata_->addEntry(ANDROID_CONTROL_MAX_REGIONS,', '\t\t0, 0, movableLens ? 1 : 0,\n\t};\n\tstaticMetadata_->addEntry(ANDROID_CONTROL_MAX_REGIONS,')
replace(caps, '\tfloat minFocusDistance = 0;', '\tfloat minFocusDistance = movableLens ? 1023.0f / 64.0f : 0;')
replace(caps, '''\tstd::vector<uint8_t> sceneModesOverride = {
\t\tANDROID_CONTROL_AE_MODE_ON,
\t\tANDROID_CONTROL_AWB_MODE_AUTO,
\t\tANDROID_CONTROL_AF_MODE_OFF,
\t};''', '''\tstd::vector<uint8_t> sceneModesOverride = {
\t\tANDROID_CONTROL_AE_MODE_ON,
\t\tANDROID_CONTROL_AWB_MODE_AUTO,
\t\tmovableLens ? uint8_t(ANDROID_CONTROL_AF_MODE_AUTO) : uint8_t(ANDROID_CONTROL_AF_MODE_OFF),
\t};''')
replace(caps, '\t/* Noise reduction modes. */', '''\tuint8_t focusCalibration = ANDROID_LENS_INFO_FOCUS_DISTANCE_CALIBRATION_UNCALIBRATED;
\tstaticMetadata_->addEntry(ANDROID_LENS_INFO_FOCUS_DISTANCE_CALIBRATION, focusCalibration);
\tavailableCharacteristicsKeys_.insert(ANDROID_LENS_INFO_FOCUS_DISTANCE_CALIBRATION);

\t/* Noise reduction modes. */''')
replace(caps, '\tuint8_t afMode = ANDROID_CONTROL_AF_MODE_OFF;', '''\tuint8_t afMode = camera_->controls().count(&controls::LensPosition)
\t\t? ANDROID_CONTROL_AF_MODE_CONTINUOUS_PICTURE : ANDROID_CONTROL_AF_MODE_OFF;''')
replace(caps, '\treturn previewTemplate;\n}', '''\tif (camera_->controls().count(&controls::LensPosition)) {
\t\tuint8_t mode = ANDROID_CONTROL_AF_MODE_CONTINUOUS_VIDEO;
\t\tpreviewTemplate->updateEntry(ANDROID_CONTROL_AF_MODE, mode);
\t}
\treturn previewTemplate;
}''')

device = 'src/android/camera_device.cpp'
replace(device, '\tif (settings.getEntry(ANDROID_STATISTICS_FACE_DETECT_MODE, &entry)) {', '''\tif (camera_->controls().count(&controls::LensPosition)) {
\t\tuint8_t mode = ANDROID_CONTROL_AF_MODE_OFF;
\t\tif (settings.getEntry(ANDROID_CONTROL_AF_MODE, &entry) && entry.count == 1) mode = entry.data.u8[0];
\t\tint afMode = controls::AfModeManual;
\t\tif (mode == ANDROID_CONTROL_AF_MODE_AUTO || mode == ANDROID_CONTROL_AF_MODE_MACRO) afMode = controls::AfModeAuto;
\t\telse if (mode == ANDROID_CONTROL_AF_MODE_CONTINUOUS_PICTURE || mode == ANDROID_CONTROL_AF_MODE_CONTINUOUS_VIDEO) afMode = controls::AfModeContinuous;
\t\tcontrols.set(controls::AfMode, afMode);
\t\tif (settings.getEntry(ANDROID_CONTROL_AF_TRIGGER, &entry) && entry.count == 1) {
\t\t\tif (entry.data.u8[0] == ANDROID_CONTROL_AF_TRIGGER_START) controls.set(controls::AfTrigger, controls::AfTriggerStart);
\t\t\telse if (entry.data.u8[0] == ANDROID_CONTROL_AF_TRIGGER_CANCEL) controls.set(controls::AfTrigger, controls::AfTriggerCancel);
\t\t}
\t\tif (settings.getEntry(ANDROID_LENS_FOCUS_DISTANCE, &entry) && entry.count == 1 && std::isfinite(entry.data.f[0]))
\t\t\tcontrols.set(controls::LensPosition, entry.data.f[0]);
\t\tif (settings.getEntry(ANDROID_CONTROL_AF_REGIONS, &entry) && entry.count >= 5) {
\t\t\tRectangle region;
\t\t\tif (entry.data.i32[4] > 0 && entry.data.i32[2] > entry.data.i32[0] && entry.data.i32[3] > entry.data.i32[1])
\t\t\t\tregion = Rectangle(entry.data.i32[0], entry.data.i32[1], entry.data.i32[2] - entry.data.i32[0], entry.data.i32[3] - entry.data.i32[1]);
\t\t\t/* Android zoomRatio defines AF regions in the post-zoom active array.
\t\t\t * Contrast is measured before the HAL's software crop and scaling.
\t\t\t */
\t\t\tif (!region.isNull() && !descriptor->zoomActive_.isNull() && descriptor->zoomRatio_ > 1.0f) {
\t\t\t\tconst Rectangle &active = descriptor->zoomActive_;
\t\t\t\tconst double ratio = descriptor->zoomRatio_;
\t\t\t\tconst double cx = active.x + active.width / 2.0;
\t\t\t\tconst double cy = active.y + active.height / 2.0;
\t\t\t\tregion = Rectangle(int(std::lround(cx + (region.x - cx) / ratio)),
\t\t\t\t\t\t   int(std::lround(cy + (region.y - cy) / ratio)),
\t\t\t\t\t\t   std::max(1U, unsigned(std::lround(region.width / ratio))),
\t\t\t\t\t\t   std::max(1U, unsigned(std::lround(region.height / ratio))));
\t\t\t}
\t\t\tcontrols.set(controls::AfWindows, std::span<const Rectangle>(&region, 1));
\t\t}
\t}

\tif (camera_->controls().count(&controls::draft::FaceDetectMode) &&
\t    settings.getEntry(ANDROID_STATISTICS_FACE_DETECT_MODE, &entry)) {''')
replace(device, '''\tvalue = ANDROID_CONTROL_AF_MODE_OFF;
\tresultMetadata->addEntry(ANDROID_CONTROL_AF_MODE, value);

\tvalue = ANDROID_CONTROL_AF_STATE_INACTIVE;
\tresultMetadata->addEntry(ANDROID_CONTROL_AF_STATE, value);

\tvalue = ANDROID_CONTROL_AF_TRIGGER_IDLE;
\tresultMetadata->addEntry(ANDROID_CONTROL_AF_TRIGGER, value);''', '''\tuint8_t afMode = ANDROID_CONTROL_AF_MODE_OFF;
\tif (settings.getEntry(ANDROID_CONTROL_AF_MODE, &entry) && entry.count == 1) afMode = entry.data.u8[0];
\tresultMetadata->addEntry(ANDROID_CONTROL_AF_MODE, afMode);
\tconst int afState = metadata.get(controls::AfState).value_or(controls::AfStateIdle);
\tconst bool autoMode = afMode == ANDROID_CONTROL_AF_MODE_AUTO || afMode == ANDROID_CONTROL_AF_MODE_MACRO;
\tconst bool locked = autoMode || metadata.get(controls::AfPauseState).value_or(controls::AfPauseStateRunning) == controls::AfPauseStatePaused;
\tvalue = ANDROID_CONTROL_AF_STATE_INACTIVE;
\tif (afState == controls::AfStateScanning) value = autoMode ? ANDROID_CONTROL_AF_STATE_ACTIVE_SCAN : ANDROID_CONTROL_AF_STATE_PASSIVE_SCAN;
\telse if (afState == controls::AfStateFocused) value = locked ? ANDROID_CONTROL_AF_STATE_FOCUSED_LOCKED : ANDROID_CONTROL_AF_STATE_PASSIVE_FOCUSED;
\telse if (afState == controls::AfStateFailed) value = locked ? ANDROID_CONTROL_AF_STATE_NOT_FOCUSED_LOCKED : ANDROID_CONTROL_AF_STATE_PASSIVE_UNFOCUSED;
\tresultMetadata->addEntry(ANDROID_CONTROL_AF_STATE, value);
\tvalue = ANDROID_CONTROL_AF_TRIGGER_IDLE;
\tif (settings.getEntry(ANDROID_CONTROL_AF_TRIGGER, &entry) && entry.count == 1) value = entry.data.u8[0];
\tresultMetadata->addEntry(ANDROID_CONTROL_AF_TRIGGER, value);
\tif (auto position = metadata.get(controls::LensPosition)) resultMetadata->addEntry(ANDROID_LENS_FOCUS_DISTANCE, *position);
\tif (settings.getEntry(ANDROID_CONTROL_AF_REGIONS, &entry) && entry.count >= 5) resultMetadata->addEntry(ANDROID_CONTROL_AF_REGIONS, entry.data.i32, 5);''')
replace(device, '\tvalue = ANDROID_LENS_STATE_STATIONARY;', '\tvalue = afState == controls::AfStateScanning ? ANDROID_LENS_STATE_MOVING : ANDROID_LENS_STATE_STATIONARY;')
print('libcamera_focus_patch=ready|pipeline=contrast|hal=af-controls-and-results|fixed-focus-cameras=unchanged')
