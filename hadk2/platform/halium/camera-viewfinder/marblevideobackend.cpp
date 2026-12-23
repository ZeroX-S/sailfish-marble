// SPDX-License-Identifier: BSD-3-Clause
#include "marblevideobackend.h"

#include <private/qdeclarativevideooutput_p.h>
#include <private/qgstreamerelementcontrol_p.h>
#include <private/qopenglcontext_p.h>

#include <QAbstractVideoFilter>
#include <QCamera>
#include <QCameraInfo>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QEvent>
#include <QLibraryInfo>
#include <QLoggingCategory>
#include <QMediaService>
#include <QMutex>
#include <QOpenGLFunctions>
#include <QOpenGLShaderProgram>
#include <QPluginLoader>
#include <QQuickWindow>
#include <QRunnable>
#include <QThreadPool>
#include <QTimer>
#include <QSGGeometryNode>
#include <QSGOpacityNode>
#include <QSGMaterial>
#include <QSharedPointer>
#include <QVideoSurfaceFormat>

#include <gst/video/gstvideosink.h>
#include <gst/video/video.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <functional>

namespace {

Q_LOGGING_CATEGORY(marbleVideo, "org.sailfishos.multimedia.marblevideo", QtWarningMsg)

struct Frame
{
    Frame(GstBuffer *buffer, const GstVideoInfo &info, int orientation, bool flipH, quint64 generation = 0, quint64 stream = 0)
        : buffer(gst_buffer_ref(buffer)), info(info), orientation(orientation), flipH(flipH), generation(generation), stream(stream) {}
    ~Frame() { gst_buffer_unref(buffer); }

    GstBuffer *const buffer;
    const GstVideoInfo info;
    const int orientation;
    const bool flipH;
    const quint64 generation;
    const quint64 stream;
};
using FramePtr = QSharedPointer<const Frame>;

QEvent::Type frameEvent()
{
    static const auto type = static_cast<QEvent::Type>(QEvent::registerEventType());
    return type;
}

constexpr int TransitionHoldMs = 2500;
// Let the replacement pipeline advance past its first exposure frame. Keeping
// the old GPU frame here also prevents rapid lens changes from freezing that
// intermediate startup image. The bound is independent of scene brightness.
constexpr int TransitionWarmupMs = 180;

int previewRotationForPosition(QCamera::Position position)
{
    // Board calibration requested for the two rear viewfinders. Keep this in
    // presentation: capture buffers and JPEG/video orientation are separate.
    return position == QCamera::BackFace ? 180 : 0;
}

quint64 nextStreamSerial()
{
    static std::atomic<quint64> next{1};
    return next.fetch_add(1, std::memory_order_relaxed);
}

// Owned by the GstVideoSink. GStreamer may still be unwinding a call when Qt
// releases its control, so the streaming thread never calls into the backend.
struct SinkState
{
    void notify()
    {
        if (receiver && !eventPending) {
            eventPending = true;
            QCoreApplication::postEvent(receiver, new QEvent(frameEvent()));
        }
    }

    const quint64 serial = nextStreamSerial();
    QMutex mutex;
    QObject *receiver = nullptr;
    FramePtr latest;
    GstVideoInfo info = {};
    int orientation = 0;
    bool flipH = false;
    bool eventPending = false;
    bool orientationReady = false;
    bool flushing = false;
    quint64 generation = 0;

    void invalidateFrame()
    {
        ++generation;
        latest.clear();
        notify();
    }
};

using MarbleVideoSink = struct {
    GstVideoSink parent;
    SinkState *state;
};
using MarbleVideoSinkClass = GstVideoSinkClass;
G_DEFINE_TYPE(MarbleVideoSink, marble_video_sink, GST_TYPE_VIDEO_SINK)

void processSinkEvent(SinkState &state, GstEvent *event)
{
    QMutexLocker lock(&state.mutex);
    switch (GST_EVENT_TYPE(event)) {
    case GST_EVENT_STREAM_START:
        state.orientationReady = false;
        state.flushing = false;
        gst_video_info_init(&state.info);
        state.invalidateFrame();
        break;
    case GST_EVENT_FLUSH_START:
        state.flushing = true;
        state.invalidateFrame();
        break;
    case GST_EVENT_FLUSH_STOP:
        state.flushing = false;
        break;
    case GST_EVENT_CAPS: {
        GstCaps *caps;
        gst_event_parse_caps(event, &caps);
        state.invalidateFrame();
        if (!gst_video_info_from_caps(&state.info, caps))
            gst_video_info_init(&state.info);
        break;
    }
    case GST_EVENT_TAG: {
        GstTagList *tags;
        gst_event_parse_tag(event, &tags);
        gchar *tag = nullptr;
        if (!gst_tag_list_get_string(tags, GST_TAG_IMAGE_ORIENTATION, &tag))
            break;
        const int previousOrientation = state.orientation;
        const bool previousFlip = state.flipH;
        const bool flip = g_str_has_prefix(tag, "flip-");
        const char *rotation = tag + (flip ? 5 : 0);
        if (!std::strcmp(rotation, "rotate-90"))
            state.orientation = 90;
        else if (!std::strcmp(rotation, "rotate-180"))
            state.orientation = 180;
        else if (!std::strcmp(rotation, "rotate-270"))
            state.orientation = 270;
        else if (!std::strcmp(rotation, "rotate-0"))
            state.orientation = 0;
        else {
            g_free(tag);
            break;
        }
        g_free(tag);
        if (!state.orientationReady || previousOrientation != state.orientation || previousFlip != flip)
            state.invalidateFrame();
        state.flipH = flip;
        state.orientationReady = true;
        break;
    }
    default:
        break;
    }
}

GstPadProbeReturn sinkEvent(GstPad *pad, GstPadProbeInfo *probe, gpointer)
{
    if (GstElement *parent = gst_pad_get_parent_element(pad)) {
        auto *sink = reinterpret_cast<MarbleVideoSink *>(parent);
        processSinkEvent(*sink->state, GST_PAD_PROBE_INFO_EVENT(probe));
        gst_object_unref(parent);
    }
    return GST_PAD_PROBE_OK;
}

GstFlowReturn showFrame(GstVideoSink *sink, GstBuffer *buffer)
{
    auto &state = *reinterpret_cast<MarbleVideoSink *>(sink)->state;
    QMutexLocker lock(&state.mutex);
    if (state.receiver && !state.flushing && state.orientationReady && state.info.finfo && GST_VIDEO_INFO_WIDTH(&state.info) > 0
            && (!state.latest || state.latest->buffer != buffer)) {
        state.latest.reset(new Frame(buffer, state.info, state.orientation, state.flipH, state.generation, state.serial));
        state.notify();
    }
    return GST_FLOW_OK;
}

gboolean stopSink(GstBaseSink *sink)
{
    auto &state = *reinterpret_cast<MarbleVideoSink *>(sink)->state;
    QMutexLocker lock(&state.mutex);
    gst_video_info_init(&state.info);
    state.orientationReady = false;
    state.flushing = false;
    state.invalidateFrame();
    return TRUE;
}

void finalizeSink(GObject *object)
{
    auto *sink = reinterpret_cast<MarbleVideoSink *>(object);
    delete sink->state;
    G_OBJECT_CLASS(marble_video_sink_parent_class)->finalize(object);
}

void marble_video_sink_class_init(MarbleVideoSinkClass *klass)
{
    static GstStaticPadTemplate pad = GST_STATIC_PAD_TEMPLATE("sink", GST_PAD_SINK, GST_PAD_ALWAYS,
        GST_STATIC_CAPS("video/x-raw, format=(string){ NV21, NV12, I420, RGBA, BGRA, RGBx, BGRx }"));
    auto *element = GST_ELEMENT_CLASS(klass);
    gst_element_class_add_static_pad_template(element, &pad);
    gst_element_class_set_static_metadata(element, "Marble Qt video sink", "Sink/Video",
        "Feeds CPU video planes to the Qt Quick scene graph", "Sailfish OS Marble");
    G_OBJECT_CLASS(klass)->finalize = finalizeSink;
    GST_BASE_SINK_CLASS(klass)->stop = stopSink;
    klass->show_frame = showFrame;
}

void marble_video_sink_init(MarbleVideoSink *sink)
{
    sink->state = new SinkState;
    gst_base_sink_set_last_sample_enabled(GST_BASE_SINK(sink), FALSE);
    GstPad *pad = GST_BASE_SINK_PAD(sink);
    gst_pad_add_probe(pad, GstPadProbeType(GST_PAD_PROBE_TYPE_EVENT_DOWNSTREAM
        | GST_PAD_PROBE_TYPE_EVENT_FLUSH), sinkEvent, nullptr, nullptr);
}

class MarbleMaterial final : public QSGMaterial
{
public:
    MarbleMaterial() { setFlag(Blending); }
    QSGMaterialType *type() const override
    {
        static QSGMaterialType type;
        return &type;
    }
    QSGMaterialShader *createShader() const override;
    int compare(const QSGMaterial *other) const override
    {
        return this == other ? 0 : std::less<const QSGMaterial *>()(this, other) ? -1 : 1;
    }

    std::array<QOpenGLSharedResourceGuard *, 3> textures = {{nullptr, nullptr, nullptr}};
    int planes = 0;
    int layout = -1;
    QVector3D y, u, v, offset;
};

class MarbleShader final : public QSGMaterialShader
{
    char const *const *attributeNames() const override
    {
        static char const *const names[] = {"position", "texcoord", nullptr};
        return names;
    }

    const char *vertexShader() const override
    {
        return "uniform highp mat4 matrix;\n"
               "attribute highp vec4 position;\n"
               "attribute highp vec2 texcoord;\n"
               "varying highp vec2 uv;\n"
               "void main() { uv = texcoord; gl_Position = matrix * position; }\n";
    }

    const char *fragmentShader() const override
    {
        return "uniform sampler2D plane0, plane1, plane2;\n"
               "uniform lowp float opacity;\n"
               "uniform int layoutMode;\n"
               "uniform mediump vec3 yScale, uScale, vScale, yuvOffset;\n"
               "varying highp vec2 uv;\n"
               "void main() {\n"
               "    if (layoutMode < 0) { gl_FragColor = vec4(0.0, 0.0, 0.0, opacity); return; }\n"
               "    mediump vec4 first = texture2D(plane0, uv);\n"
               "    mediump vec3 rgb = layoutMode == 1 ? first.bgr : first.rgb;\n"
               "    if (layoutMode >= 2) {\n"
               "        mediump vec4 second = texture2D(plane1, uv);\n"
               "        mediump float v = layoutMode == 2 ? second.a : (layoutMode == 4 ? second.g : texture2D(plane2, uv).r);\n"
               "        mediump vec3 yuv = vec3(first.r, second.r, v) + yuvOffset;\n"
               "        rgb = clamp(yuv.x * yScale + yuv.y * uScale + yuv.z * vScale, 0.0, 1.0);\n"
               "    }\n"
               "    gl_FragColor = vec4(rgb, 1.0) * opacity;\n"
               "}\n";
    }

    void initialize() override
    {
        m_matrix = program()->uniformLocation("matrix");
        m_opacity = program()->uniformLocation("opacity");
        m_layout = program()->uniformLocation("layoutMode");
        m_y = program()->uniformLocation("yScale");
        m_u = program()->uniformLocation("uScale");
        m_v = program()->uniformLocation("vScale");
        m_offset = program()->uniformLocation("yuvOffset");
        program()->setUniformValue("plane0", 0);
        program()->setUniformValue("plane1", 1);
        program()->setUniformValue("plane2", 2);
    }

    void updateState(const RenderState &state, QSGMaterial *next, QSGMaterial *) override
    {
        auto *material = static_cast<MarbleMaterial *>(next);
        if (state.isMatrixDirty())
            program()->setUniformValue(m_matrix, state.combinedMatrix());
        if (state.isOpacityDirty())
            program()->setUniformValue(m_opacity, state.opacity());
        program()->setUniformValue(m_layout, material->layout);
        program()->setUniformValue(m_y, material->y);
        program()->setUniformValue(m_u, material->u);
        program()->setUniformValue(m_v, material->v);
        program()->setUniformValue(m_offset, material->offset);
        auto *gl = QOpenGLContext::currentContext()->functions();
        for (int i = 0; i < material->planes; ++i) {
            gl->glActiveTexture(GL_TEXTURE0 + i);
            gl->glBindTexture(GL_TEXTURE_2D, material->textures[i]->id());
        }
        gl->glActiveTexture(GL_TEXTURE0);
    }

    int m_matrix, m_opacity, m_layout, m_y, m_u, m_v, m_offset;
};

QSGMaterialShader *MarbleMaterial::createShader() const
{
    return new MarbleShader;
}

QVideoFrame filterFrame(const Frame &source)
{
    const GstVideoInfo &input = source.info;
    GstVideoInfo output;
    const int width = input.width > 640 ? 640 : input.width;
    const int height = input.width > 640 ? qMax(2, int(qint64(input.height) * width / input.width) & ~1)
                                         : input.height;
    gst_video_info_set_format(&output, GST_VIDEO_FORMAT_BGRA, width, height);
    output.fps_n = input.fps_n;
    output.fps_d = input.fps_d;
    output.par_n = input.par_n;
    output.par_d = input.par_d;
    output.interlace_mode = input.interlace_mode;
    if (output.size > INT_MAX)
        return {};

    // Qt RGB32 is 0xffRRGGBB, laid out as B, G, R, A on little-endian aarch64.
    QVideoFrame frame(output.size, QSize(width, height), output.stride[0], QVideoFrame::Format_RGB32);
    if (!frame.map(QAbstractVideoBuffer::WriteOnly))
        return {};
    auto *config = gst_structure_new("marble-filter-conversion",
        GST_VIDEO_CONVERTER_OPT_ALPHA_MODE, GST_TYPE_VIDEO_ALPHA_MODE, GST_VIDEO_ALPHA_MODE_SET,
        GST_VIDEO_CONVERTER_OPT_ALPHA_VALUE, G_TYPE_DOUBLE, 1.0, nullptr);
    auto *converter = gst_video_converter_new(&input, &output, config);
    GstVideoFrame from, to;
    bool converted = false;
    if (converter && gst_video_frame_map(&from, &input, source.buffer, GST_MAP_READ)) {
        GstBuffer *buffer = gst_buffer_new_wrapped_full(GstMemoryFlags(0), frame.bits(),
            frame.mappedBytes(), 0, frame.mappedBytes(), nullptr, nullptr);
        if (gst_video_frame_map(&to, &output, buffer, GST_MAP_WRITE)) {
            gst_video_converter_frame(converter, &from, &to);
            gst_video_frame_unmap(&to);
            converted = true;
        }
        gst_buffer_unref(buffer);
        gst_video_frame_unmap(&from);
    }
    if (converter)
        gst_video_converter_free(converter);
    frame.unmap();
    return converted ? frame : QVideoFrame();
}

struct FilterSample
{
    QVideoFrame frame;
    std::atomic<bool> ready{false};
};

class FilterConversion final : public QRunnable
{
public:
    FilterConversion(const FramePtr &frame, const QSharedPointer<FilterSample> &sample, QQuickWindow *window)
        : m_frame(frame), m_sample(sample), m_window(window) {}

    void run() override
    {
        m_sample->frame = filterFrame(*m_frame);
        m_frame.clear();
        m_sample->ready.store(true, std::memory_order_release);
        // Dereference the guarded window only on the GUI thread.
        const auto window = m_window;
        if (auto *app = QCoreApplication::instance())
            QTimer::singleShot(0, app, [window] { if (window) window->update(); });
    }

private:
    FramePtr m_frame;
    QSharedPointer<FilterSample> m_sample;
    QPointer<QQuickWindow> m_window;
};

class MarbleVideoNode final : public QSGGeometryNode
{
public:
    explicit MarbleVideoNode(QQuickWindow *window)
        : m_geometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 4), m_window(window)
    {
        setGeometry(&m_geometry);
        setMaterial(&m_material);
        setFlag(UsePreprocess);
    }

    ~MarbleVideoNode() override
    {
        for (const auto &slot : m_textures)
            for (auto *texture : slot)
                if (texture)
                    texture->free();
        for (const auto &filter : m_filters)
            delete filter.runnable;
    }

    void setFrame(const FramePtr &frame)
    {
        if (frame != m_frame) {
            m_frame = frame;
            markDirty(DirtyMaterial);
        }
    }

    void setFrameGeometry(const QRectF &rect, int outputOrientation, const Frame &frame, bool mirror, int previewRotation = 0)
    {
        // Match Nemo's output-to-texture transform for the droidcamsrc mount tag.
        const int orientation = qNormalizedOrientation(outputOrientation - frame.orientation + previewRotation);
        const bool quarterTurn = frame.orientation % 180 != 0;
        const bool hMirror = (mirror && !quarterTurn) != frame.flipH;
        const bool vMirror = mirror && quarterTurn;
        if (m_orientation != orientation || m_horizontalMirror != hMirror || m_verticalMirror != vMirror)
            qCInfo(marbleVideo) << "Marble preview transform" << "outputOrientation" << outputOrientation
                                << "frameOrientation" << frame.orientation << "frameFlipH" << frame.flipH
                                << "mirror" << mirror << "previewRotation" << previewRotation << "orientation" << orientation
                                << "hMirror" << hMirror << "vMirror" << vMirror;
        if (m_orientation != orientation || m_horizontalMirror != hMirror || m_verticalMirror != vMirror)
            qInfo("marble_viewfinder_preview_rotation=ready|tag=%d|output=%d|rear_correction=%d|render_rotation=%d|front_mirror=%d",
                  frame.orientation, outputOrientation, previewRotation, orientation, mirror ? 1 : 0);
        setBoundingRect(rect, orientation, hMirror, vMirror);
    }

    void setBoundingRect(const QRectF &rect, int orientation, bool horizontalMirror, bool verticalMirror)
    {
        if (m_rect == rect && m_orientation == orientation && m_horizontalMirror == horizontalMirror
                && m_verticalMirror == verticalMirror)
            return;
        m_rect = rect;
        m_orientation = orientation;
        m_horizontalMirror = horizontalMirror;
        m_verticalMirror = verticalMirror;

        // NemoVideoTextureBackend orders UV corners clockwise and the strip TL, BL, TR, BR.
        const float u[] = {0, 1, 1, 0};
        const float v[] = {0, 0, 1, 1};
        const int corners[] = {0, 3, 1, 2};
        const int offset = orientation / 90;
        auto *vertex = m_geometry.vertexDataAsTexturedPoint2D();
        for (int i = 0; i < 4; ++i) {
            const int corner = (corners[i] + offset) % 4;
            vertex[i].set(i < 2 ? rect.left() : rect.right(), i % 2 ? rect.bottom() : rect.top(),
                horizontalMirror ? 1 - u[corner] : u[corner], verticalMirror ? 1 - v[corner] : v[corner]);
        }
        markDirty(DirtyGeometry);
    }

    void syncFilters(const QVector<QPointer<QAbstractVideoFilter>> &filters)
    {
        QVector<Filter> active;
        for (const auto &filter : filters) {
            if (!filter || !filter->isActive())
                continue;
            auto existing = std::find_if(m_filters.begin(), m_filters.end(), [&](const Filter &entry) {
                return entry.filter == filter;
            });
            if (existing == m_filters.end()) {
                active.append({filter, filter->createFilterRunnable()});
            } else {
                active.append(*existing);
                m_filters.erase(existing);
            }
        }
        for (const auto &filter : m_filters)
            delete filter.runnable;
        m_filters.swap(active);
        if (m_filters.isEmpty()) {
            m_filterSample.clear();
            m_filterTimer.invalidate();
        }
    }

    bool hasTexture() const
    {
        return m_material.layout >= 0 && m_material.textures[0] && m_material.textures[0]->id();
    }

    void freezeFrame()
    {
        // The uploaded GL planes are independent of the camera's buffer pool.
        // Drop CPU buffers before the old device finishes stopping.
        m_frame.clear();
        m_uploaded.clear();
        m_filterSample.clear();
        m_filterTimer.invalidate();
    }

    void preprocess() override
    {
        if (!m_frame)
            return;
        runFilters();
        if (m_frame == m_uploaded.toStrongRef() && m_material.textures[0] && m_material.textures[0]->id())
            return;
        GstVideoFrame frame;
        if (!gst_video_frame_map(&frame, &m_frame->info, m_frame->buffer, GST_MAP_READ))
            return;
        const bool uploaded = upload(frame);
        gst_video_frame_unmap(&frame);
        if (uploaded && !m_filterSample && (!m_filterTimer.isValid() || m_filterTimer.elapsed() >= 333)
                && std::any_of(m_filters.cbegin(), m_filters.cend(), [](const Filter &f) { return f.runnable; })) {
            m_filterSample = QSharedPointer<FilterSample>::create();
            QThreadPool::globalInstance()->start(new FilterConversion(m_frame, m_filterSample, m_window));
        }
        m_uploaded = m_frame;
    }

private:
    bool upload(const GstVideoFrame &frame)
    {
        const auto format = GST_VIDEO_FRAME_FORMAT(&frame);
        const QSize size(GST_VIDEO_FRAME_WIDTH(&frame), GST_VIDEO_FRAME_HEIGHT(&frame));
        const int planes = GST_VIDEO_FRAME_N_PLANES(&frame);
        if (planes < 1 || planes > 3)
            return false;
        std::array<int, 3> rowBytes;
        for (int plane = 0; plane < planes; ++plane) {
            const qint64 bytes = qint64(GST_VIDEO_FRAME_COMP_WIDTH(&frame, plane))
                * GST_VIDEO_FRAME_COMP_PSTRIDE(&frame, plane);
            const int rows = GST_VIDEO_FRAME_COMP_HEIGHT(&frame, plane);
            const int stride = GST_VIDEO_FRAME_PLANE_STRIDE(&frame, plane);
            if (bytes <= 0 || rows <= 0 || bytes > INT_MAX / rows
                    || (rows > 1 && qAbs(qint64(stride)) < bytes))
                return false;
            rowBytes[plane] = int(bytes);
        }
        m_textureSlot ^= 1;
        auto &textures = m_textures[m_textureSlot];
        const bool reallocate = m_sizes[m_textureSlot] != size || m_formats[m_textureSlot] != format;
        m_sizes[m_textureSlot] = size;
        m_formats[m_textureSlot] = format;

        auto *context = QOpenGLContext::currentContext();
        auto *gl = context->functions();
        const bool sizedRg = context->format().majorVersion() >= 3;
        const bool textureRg = sizedRg || context->hasExtension(QByteArrayLiteral("GL_EXT_texture_rg"));
        const bool nv21 = format == GST_VIDEO_FORMAT_NV21;
        const bool interleavedChroma = nv21 || format == GST_VIDEO_FORMAT_NV12;
        m_material.planes = planes;
        m_material.layout = interleavedChroma ? (textureRg ? 4 : 2)
            : format == GST_VIDEO_FORMAT_I420 ? 3
            : (format == GST_VIDEO_FORMAT_BGRA || format == GST_VIDEO_FORMAT_BGRx) ? 1 : 0;
        if (planes > 1) {
            setColorConversion(frame.info.colorimetry);
            // The shader samples the interleaved bytes in storage order.
            if (nv21)
                std::swap(m_material.u, m_material.v);
        }

        GLint alignment;
        gl->glGetIntegerv(GL_UNPACK_ALIGNMENT, &alignment);
        gl->glPixelStorei(GL_UNPACK_ALIGNMENT, 1);

        for (int plane = 0; plane < m_material.planes; ++plane) {
            const int width = GST_VIDEO_FRAME_COMP_WIDTH(&frame, plane);
            const int height = GST_VIDEO_FRAME_COMP_HEIGHT(&frame, plane);
            // ES2 EXT_texture_rg uses unsized internal formats with UNSIGNED_BYTE.
            const bool chromaPair = interleavedChroma && plane == 1;
            const GLenum channels = planes == 1 ? GL_RGBA : textureRg ? (chromaPair ? GL_RG : GL_RED)
                : (chromaPair ? GL_LUMINANCE_ALPHA : GL_LUMINANCE);
            const GLint internal = planes > 1 && sizedRg ? (chromaPair ? GL_RG8 : GL_R8) : channels;
            const int stride = GST_VIDEO_FRAME_PLANE_STRIDE(&frame, plane);
            const int bytes = rowBytes[plane];
            auto *pixels = static_cast<const char *>(GST_VIDEO_FRAME_PLANE_DATA(&frame, plane));
            if (stride != bytes) {
                m_staging.resize(bytes * height);
                for (int row = 0; row < height; ++row)
                    std::memcpy(m_staging.data() + row * bytes, pixels + qptrdiff(row) * stride, bytes);
                pixels = m_staging.constData();
            }

            gl->glActiveTexture(GL_TEXTURE0 + plane);
            auto *&texture = textures[plane];
            const bool allocate = !texture || !texture->id();
            if (allocate) {
                if (texture)
                    texture->free();
                GLuint id;
                gl->glGenTextures(1, &id);
                texture = new QOpenGLSharedResourceGuard(context, id, [](QOpenGLFunctions *f, GLuint name) {
                    f->glDeleteTextures(1, &name);
                });
            }
            gl->glBindTexture(GL_TEXTURE_2D, texture->id());
            if (allocate) {
                gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
                gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
                gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
                gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            }
            if (reallocate || allocate)
                gl->glTexImage2D(GL_TEXTURE_2D, 0, internal, width, height, 0, channels, GL_UNSIGNED_BYTE, pixels);
            else
                gl->glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, width, height, channels, GL_UNSIGNED_BYTE, pixels);
        }
        m_material.textures = textures;
        gl->glPixelStorei(GL_UNPACK_ALIGNMENT, alignment);
        gl->glActiveTexture(GL_TEXTURE0);
        if (m_loggedFormat != format) {
            qCInfo(marbleVideo) << "Marble viewfinder texture upload"
                                << gst_video_format_to_string(format) << size;
            m_loggedFormat = format;
        }
        return true;
    }

    void setColorConversion(const GstVideoColorimetry &color)
    {
        double kr, kb;
        if (!gst_video_color_matrix_get_Kr_Kb(color.matrix, &kr, &kb)) {
            kr = 0.299;
            kb = 0.114;
        }
        const double kg = 1 - kr - kb;
        const bool full = color.range == GST_VIDEO_COLOR_RANGE_0_255;
        const float y = full ? 1.0f : 255.0f / 219;
        const float c = full ? 1.0f : 255.0f / 224;
        m_material.offset = QVector3D(full ? 0.0f : -16.0f / 255, -128.0f / 255, -128.0f / 255);
        m_material.y = QVector3D(y, y, y);
        m_material.u = QVector3D(0, -c * 2 * kb * (1 - kb) / kg, c * 2 * (1 - kb));
        m_material.v = QVector3D(c * 2 * (1 - kr), -c * 2 * kr * (1 - kr) / kg, 0);
    }

    void runFilters()
    {
        if (!m_filterSample || !m_filterSample->ready.load(std::memory_order_acquire))
            return;
        QVideoFrame frame = m_filterSample->frame;
        m_filterSample.clear();
        m_filterTimer.start();
        if (!frame.isValid())
            return;

        // QVideoFilterRunnable can use the current GL context.
        QVector<QVideoFilterRunnable *> runnables;
        for (const auto &entry : m_filters)
            if (entry.filter && entry.runnable)
                runnables.append(entry.runnable);
        for (int i = 0; i < runnables.size(); ++i) {
            const QVideoSurfaceFormat format(frame.size(), frame.pixelFormat(), frame.handleType());
            const auto flags = i == runnables.size() - 1 ? QVideoFilterRunnable::LastInChain
                                                       : QVideoFilterRunnable::RunFlags();
            const QVideoFrame result = runnables[i]->run(&frame, format, flags);
            if (result.isValid() && result.handleType() == QAbstractVideoBuffer::NoHandle
                    && (result.pixelFormat() == QVideoFrame::Format_BGRA32
                        || result.pixelFormat() == QVideoFrame::Format_RGB32))
                frame = result;
        }
    }

    struct Filter {
        QPointer<QAbstractVideoFilter> filter;
        QVideoFilterRunnable *runnable;
    };

    MarbleMaterial m_material;
    QSGGeometry m_geometry;
    FramePtr m_frame;
    QWeakPointer<const Frame> m_uploaded;
    QPointer<QQuickWindow> m_window;
    QByteArray m_staging;
    std::array<QOpenGLSharedResourceGuard *, 3> m_textures[2] = {};
    QSize m_sizes[2];
    GstVideoFormat m_formats[2] = {};
    int m_textureSlot = 1;
    GstVideoFormat m_loggedFormat = GST_VIDEO_FORMAT_UNKNOWN;
    QRectF m_rect;
    int m_orientation = -1;
    bool m_horizontalMirror = false, m_verticalMirror = false;
    QVector<Filter> m_filters;
    QElapsedTimer m_filterTimer;
    QSharedPointer<FilterSample> m_filterSample;
};

// Keep the last *presented* geometry and textures while the replacement
// stream starts. A frozen node never receives the new lens's transform.
class MarbleTransitionNode final : public QSGNode
{
public:
    explicit MarbleTransitionNode(QQuickWindow *window) : m_window(window) {}

    void freeze()
    {
        if (!m_live)
            return;
        m_live->freezeFrame();
        if (m_live->hasTexture() && (!m_hold || m_liveOpacity->opacity() >= 0.5)) {
            retireHold();
            m_holdOpacity = m_liveOpacity;
            m_hold = m_live;
            m_holdOpacity->setOpacity(1.0);
            m_holdAge.start();
            qInfo("marble_viewfinder_transition=holding|generation=%llu",
                  static_cast<unsigned long long>(m_generation));
        } else {
            removeChildNode(m_liveOpacity);
            delete m_liveOpacity;
        }
        m_live = nullptr;
        m_liveOpacity = nullptr;
    }

    void expireHold()
    {
        if (m_hold && m_holdAge.isValid() && m_holdAge.elapsed() >= TransitionHoldMs) {
            qInfo("marble_viewfinder_transition=hold-expired|timeout_ms=%d", TransitionHoldMs);
            retireHold();
        }
    }

    void present(const FramePtr &frame, const QRectF &rect, int orientation,
                 bool mirror, int previewRotation, const QVector<QPointer<QAbstractVideoFilter>> &filters, qreal progress)
    {
        if (m_live && (m_generation != frame->generation || m_stream != frame->stream))
            freeze();
        if (!m_live) {
            m_liveOpacity = new QSGOpacityNode;
            m_live = new MarbleVideoNode(m_window);
            m_liveOpacity->appendChildNode(m_live);
            appendChildNode(m_liveOpacity);
            m_generation = frame->generation;
            m_stream = frame->stream;
            qInfo("marble_viewfinder_transition=presenting|generation=%llu|crossfade=%d|warmup_ms=%d",
                  static_cast<unsigned long long>(m_generation), m_hold ? 1 : 0, m_hold ? TransitionWarmupMs : 0);
        }
        m_liveOpacity->setOpacity(m_hold ? progress : 1.0);
        m_live->setFrameGeometry(rect, orientation, *frame, mirror, previewRotation);
        m_live->setFrame(frame);
        m_live->syncFilters(filters);
        if (progress >= 1.0)
            retireHold();
    }

private:
    void retireHold()
    {
        if (!m_holdOpacity)
            return;
        removeChildNode(m_holdOpacity);
        delete m_holdOpacity;
        m_holdOpacity = nullptr;
        m_hold = nullptr;
        m_holdAge.invalidate();
        qInfo("marble_viewfinder_transition=released-held-texture");
    }

    QQuickWindow *m_window;
    MarbleVideoNode *m_live = nullptr;
    MarbleVideoNode *m_hold = nullptr;
    QSGOpacityNode *m_liveOpacity = nullptr;
    QSGOpacityNode *m_holdOpacity = nullptr;
    quint64 m_generation = 0;
    quint64 m_stream = 0;
    QElapsedTimer m_holdAge;
};

QCamera *cameraSource(QDeclarativeVideoOutput *output)
{
    QObject *source = output->source();
    if (auto *camera = qobject_cast<QCamera *>(source))
        return camera;
    return source ? qobject_cast<QCamera *>(source->property("mediaObject").value<QObject *>()) : nullptr;
}

class MarbleVideoBackend final : public QObject, public QDeclarativeVideoBackend
{
public:
    explicit MarbleVideoBackend(QDeclarativeVideoOutput *output) : QDeclarativeVideoBackend(output)
    {
        qInfo("marble_viewfinder_backend=created");
        QTimer::singleShot(TransitionHoldMs + 64, this, [this] { q->update(); });
        m_fadeTick.setInterval(16);
        connect(&m_fadeTick, &QTimer::timeout, this, [this] {
            if (m_fade.elapsed() >= TransitionWarmupMs + FadeMs)
                m_fadeTick.stop();
            q->update();
        });
    }

    ~MarbleVideoBackend() override
    {
        qInfo("marble_viewfinder_backend=destroyed");
        releaseControl();
        if (m_sink)
            gst_object_unref(m_sink);
    }

    bool init(QMediaService *service) override
    {
        if (!service)
            return false;
        QMediaControl *control = service->requestControl(QGStreamerVideoSinkControl_iid);
        if (!control)
            return false;
        m_control = qobject_cast<QGStreamerElementControl *>(control);
        if (!m_control) {
            service->releaseControl(control);
            return false;
        }

        m_service = service;
        m_sink = static_cast<MarbleVideoSink *>(g_object_new(marble_video_sink_get_type(), nullptr));
        gst_object_ref_sink(m_sink);
        m_sink->state->receiver = this;
        connect(q, &QDeclarativeVideoOutput::sourceChanged, this, &MarbleVideoBackend::sourceChanged);
        sourceChanged();
        m_control->setElement(GST_ELEMENT(m_sink));
        qCInfo(marbleVideo) << "Marble video sink selected";
        return true;
    }

    void releaseSource() override {}

    void releaseControl() override
    {
        if (m_sink) {
            QMutexLocker lock(&m_sink->state->mutex);
            m_sink->state->receiver = nullptr;
            m_sink->state->latest.clear();
        }
        if (m_service && m_control)
            m_service->releaseControl(m_control);
        m_control.clear();
    }

    void itemChange(QQuickItem::ItemChange, const QQuickItem::ItemChangeData &) override {}
    QAbstractVideoSurface *videoSurface() const override { return nullptr; }
    QSize nativeSize() const override { return m_nativeSize; }
    void updateGeometry() override
    {
        const QRectF content = q->contentRect();
        if (m_nativeSize.isValid() && m_lastContentRect != content) {
            m_lastContentRect = content;
            qCInfo(marbleVideo) << "Marble VideoOutput contentRect" << content;
        }
    }

    QRectF adjustedViewport() const override
    {
        const QRectF bounds = q->boundingRect();
        QSize oriented = m_nativeSize;
        if (q->orientation() % 180)
            oriented.transpose();
        QRectF rect(QPointF(), QSizeF(oriented).scaled(bounds.size(), Qt::KeepAspectRatio));
        rect.moveCenter(bounds.center());
        return rect;
    }

    QSGNode *updatePaintNode(QSGNode *oldNode, QQuickItem::UpdatePaintNodeData *) override
    {
        bool current = false;
        if (m_sink && m_frame) {
            const auto &state = *m_sink->state;
            QMutexLocker lock(&m_sink->state->mutex);
            current = m_frame->generation == state.generation;
        }
        auto *node = static_cast<MarbleTransitionNode *>(oldNode);
        if (!current) {
            if (node) {
                node->freeze();
                node->expireHold();
            }
            return node;
        }
        if (!node)
            node = new MarbleTransitionNode(q->window());
        const qreal progress = qBound(qreal(0), qreal(m_fade.elapsed() - TransitionWarmupMs) / FadeMs, qreal(1));
        node->present(m_frame, adjustedViewport(), q->orientation(), m_mirror, m_previewRotation, m_filters, progress);
        return node;
    }

    void appendFilter(QAbstractVideoFilter *filter) override
    {
        if (!filter || m_filters.contains(filter))
            return;
        m_filters.append(filter);
        connect(filter, &QAbstractVideoFilter::activeChanged, this, [this] { q->update(); });
        connect(filter, &QObject::destroyed, this, [this] { q->update(); });
        q->update();
    }

    void clearFilters() override
    {
        for (const auto &filter : m_filters) {
            if (filter)
                disconnect(filter, nullptr, this, nullptr);
        }
        m_filters.clear();
        q->update();
    }

    bool event(QEvent *event) override
    {
        if (event->type() != frameEvent())
            return QObject::event(event);
        const FramePtr previous = m_frame;
        {
            auto &state = *m_sink->state;
            QMutexLocker lock(&state.mutex);
            m_frame = state.latest;
            state.eventPending = false;
        }
        if (m_frame) {
            if (!previous || previous->generation != m_frame->generation || previous->stream != m_frame->stream) {
                m_fade.start();
                m_fadeTick.start();
            }
            const auto &info = m_frame->info;
            const int width = qBound<qint64>(1, qint64(info.width) * info.par_n / qMax(info.par_d, 1), INT_MAX);
            QSize implicitSize(width, info.height);
            if (m_frame->orientation % 180)
                implicitSize.transpose();
            if (m_nativeSize != implicitSize) {
                m_nativeSize = implicitSize;
                QMetaObject::invokeMethod(q, "_q_updateNativeSize", Qt::DirectConnection);
                qCInfo(marbleVideo) << "Marble video geometry" << info.width << info.height
                                    << m_frame->orientation << m_nativeSize;
            }
        } else {
            // A failed replacement must not leave an indefinitely frozen preview.
            QTimer::singleShot(TransitionHoldMs + 64, this, [this] { q->update(); });
        }
        q->update();
        return true;
    }

private:
    void sourceChanged()
    {
        if (m_camera)
            disconnect(m_camera, nullptr, this, nullptr);
        m_camera = cameraSource(q);
        if (m_camera) {
            connect(m_camera, &QCamera::stateChanged, this, &MarbleVideoBackend::updateMirror);
            connect(m_camera, &QCamera::statusChanged, this, &MarbleVideoBackend::updateMirror);
        }
        updateMirror();
    }

    void updateMirror()
    {
        const QCameraInfo info = m_camera ? QCameraInfo(*m_camera) : QCameraInfo();
        const bool mirror = m_camera && info.position() == QCamera::FrontFace;
        const int previewRotation = m_camera ? previewRotationForPosition(info.position()) : 0;
        if (m_mirror != mirror || m_previewRotation != previewRotation) {
            m_mirror = mirror;
            m_previewRotation = previewRotation;
            qInfo("marble_camera_preview_calibration=ready|device=%s|position=%d|rotation=%d",
                  qPrintable(info.deviceName()), int(info.position()), previewRotation);
            m_frame.clear();
            if (m_sink) {
                auto &state = *m_sink->state;
                QMutexLocker lock(&state.mutex);
                state.invalidateFrame();
            }
            q->update();
        }
    }

    MarbleVideoSink *m_sink = nullptr;
    QPointer<QGStreamerElementControl> m_control;
    QPointer<QCamera> m_camera;
    QSize m_nativeSize;
    QRectF m_lastContentRect;
    enum { FadeMs = 140 };
    QElapsedTimer m_fade;
    QTimer m_fadeTick;
    FramePtr m_frame; // GUI thread, also read while the GUI thread is blocked in scene-graph sync.
    QVector<QPointer<QAbstractVideoFilter>> m_filters;
    bool m_mirror = false;
    int m_previewRotation = 0;
};

} // namespace

QDeclarativeVideoBackend *MarbleVideoBackendPlugin::create(QDeclarativeVideoOutput *parent)
{
    if (cameraSource(parent)) {
        gst_init(nullptr, nullptr);
        return new MarbleVideoBackend(parent);
    }

    // Keep the original factory outside Qt's declarative backend scan, so
    // discovery order cannot select it for the camera before this factory.
    static QPluginLoader stock(QLibraryInfo::location(QLibraryInfo::PluginsPath)
        + QStringLiteral("/video/marble-stock/libgstnemovideotexturebackend.so"));
    auto *factory = qobject_cast<QDeclarativeVideoBackendFactoryInterface *>(stock.instance());
    if (!factory) {
        qCWarning(marbleVideo) << "Could not load stock video backend" << stock.errorString();
        return nullptr;
    }
    return factory->create(parent);
}
