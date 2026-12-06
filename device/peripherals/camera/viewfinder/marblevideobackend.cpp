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
#include <QLoggingCategory>
#include <QMediaService>
#include <QMutex>
#include <QOpenGLFunctions>
#include <QOpenGLShaderProgram>
#include <QQuickWindow>
#include <QRunnable>
#include <QThreadPool>
#include <QTimer>
#include <QSGGeometryNode>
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
    Frame(GstBuffer *buffer, const GstVideoInfo &info, int orientation, bool flipH)
        : buffer(gst_buffer_ref(buffer)), info(info), orientation(orientation), flipH(flipH) {}
    ~Frame() { gst_buffer_unref(buffer); }

    GstBuffer *const buffer;
    const GstVideoInfo info;
    const int orientation;
    const bool flipH;
};
using FramePtr = QSharedPointer<const Frame>;

QEvent::Type frameEvent()
{
    static const auto type = static_cast<QEvent::Type>(QEvent::registerEventType());
    return type;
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

    QMutex mutex;
    QObject *receiver = nullptr;
    FramePtr latest;
    GstVideoInfo info = {};
    int orientation = 0;
    bool flipH = false;
    bool eventPending = false;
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
        state.orientation = 0;
        state.flipH = false;
        state.latest.clear();
        state.notify();
        break;
    case GST_EVENT_FLUSH_START:
        state.latest.clear();
        state.notify();
        break;
    case GST_EVENT_CAPS: {
        GstCaps *caps;
        gst_event_parse_caps(event, &caps);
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
        const bool flip = g_str_has_prefix(tag, "flip-");
        const char *rotation = tag + (flip ? 5 : 0);
        if (!std::strcmp(rotation, "rotate-90"))
            state.orientation = 90;
        else if (!std::strcmp(rotation, "rotate-180"))
            state.orientation = 180;
        else if (!std::strcmp(rotation, "rotate-270"))
            state.orientation = 270;
        else
            state.orientation = 0;
        state.flipH = flip;
        g_free(tag);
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
    if (state.receiver && state.info.finfo && GST_VIDEO_INFO_WIDTH(&state.info) > 0
            && (!state.latest || state.latest->buffer != buffer)) {
        state.latest.reset(new Frame(buffer, state.info, state.orientation, state.flipH));
        state.notify();
    }
    return GST_FLOW_OK;
}

gboolean stopSink(GstBaseSink *sink)
{
    auto &state = *reinterpret_cast<MarbleVideoSink *>(sink)->state;
    QMutexLocker lock(&state.mutex);
    gst_video_info_init(&state.info);
    state.orientation = 0;
    state.flipH = false;
    state.latest.clear();
    state.notify();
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
        GST_STATIC_CAPS("video/x-raw, format=(string){ NV12, I420, RGBA, BGRA, RGBx, BGRx }"));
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

    void preprocess() override
    {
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
        const bool nv12 = format == GST_VIDEO_FORMAT_NV12;
        m_material.planes = planes;
        m_material.layout = nv12 ? (textureRg ? 4 : 2)
            : format == GST_VIDEO_FORMAT_I420 ? 3
            : (format == GST_VIDEO_FORMAT_BGRA || format == GST_VIDEO_FORMAT_BGRx) ? 1 : 0;
        if (m_material.planes > 1)
            setColorConversion(frame.info.colorimetry);
        if (nv12 && !m_loggedNv12) {
            const char *channels = sizedRg ? "R8/RG8" : textureRg ? "RED/RG" : "LUMINANCE/LUMINANCE_ALPHA";
            qCInfo(marbleVideo).noquote() << QStringLiteral("marble_camera_gl=ready|format=%1|texture_slots=2")
                .arg(QString::fromLatin1(channels));
            m_loggedNv12 = true;
        }

        GLint alignment;
        gl->glGetIntegerv(GL_UNPACK_ALIGNMENT, &alignment);
        gl->glPixelStorei(GL_UNPACK_ALIGNMENT, 1);

        for (int plane = 0; plane < m_material.planes; ++plane) {
            const int width = GST_VIDEO_FRAME_COMP_WIDTH(&frame, plane);
            const int height = GST_VIDEO_FRAME_COMP_HEIGHT(&frame, plane);
            // ES2 EXT_texture_rg uses unsized internal formats with UNSIGNED_BYTE.
            const bool chromaPair = nv12 && plane == 1;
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
    bool m_loggedNv12 = false;
    QRectF m_rect;
    int m_orientation = -1;
    bool m_horizontalMirror = false, m_verticalMirror = false;
    QVector<Filter> m_filters;
    QElapsedTimer m_filterTimer;
    QSharedPointer<FilterSample> m_filterSample;
};

class MarbleVideoBackend final : public QObject, public QDeclarativeVideoBackend
{
public:
    explicit MarbleVideoBackend(QDeclarativeVideoOutput *output) : QDeclarativeVideoBackend(output) {}

    ~MarbleVideoBackend() override
    {
        releaseControl();
        if (m_sink)
            gst_object_unref(m_sink);
    }

    bool init(QMediaService *service) override
    {
        if (!service)
            return false;
        // The platform's EGL-image backend takes precedence if its sink can be created.
        if (GstElement *droid = gst_element_factory_make("droideglsink", nullptr)) {
            gst_object_unref(droid);
            return false;
        }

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
        if (!m_frame) {
            delete oldNode;
            return nullptr;
        }
        auto *node = oldNode ? static_cast<MarbleVideoNode *>(oldNode) : new MarbleVideoNode(q->window());
        const int orientation = qNormalizedOrientation(q->orientation() - m_frame->orientation);
        const bool quarterTurn = m_frame->orientation % 180 != 0;
        const bool hMirror = m_mirror && !quarterTurn;
        const bool vMirror = m_mirror && quarterTurn;
        node->setBoundingRect(adjustedViewport(), orientation, hMirror != m_frame->flipH, vMirror);
        node->setFrame(m_frame);
        node->syncFilters(m_filters);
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
        {
            auto &state = *m_sink->state;
            QMutexLocker lock(&state.mutex);
            m_frame = state.latest;
            state.eventPending = false;
        }
        if (m_frame) {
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
        }
        q->update();
        return true;
    }

private:
    void sourceChanged()
    {
        if (m_camera)
            disconnect(m_camera, nullptr, this, nullptr);
        QObject *source = q->source();
        m_camera = source ? qobject_cast<QCamera *>(source->property("mediaObject").value<QObject *>()) : nullptr;
        if (m_camera) {
            connect(m_camera, &QCamera::stateChanged, this, &MarbleVideoBackend::updateMirror);
            connect(m_camera, &QCamera::statusChanged, this, &MarbleVideoBackend::updateMirror);
        }
        updateMirror();
    }

    void updateMirror()
    {
        const bool mirror = m_camera && QCameraInfo(*m_camera).position() == QCamera::FrontFace;
        if (m_mirror != mirror) {
            m_mirror = mirror;
            q->update();
        }
    }

    MarbleVideoSink *m_sink = nullptr;
    QPointer<QGStreamerElementControl> m_control;
    QPointer<QCamera> m_camera;
    QSize m_nativeSize;
    QRectF m_lastContentRect;
    FramePtr m_frame; // GUI thread, also read while the GUI thread is blocked in scene-graph sync.
    QVector<QPointer<QAbstractVideoFilter>> m_filters;
    bool m_mirror = false;
};

} // namespace

QDeclarativeVideoBackend *MarbleVideoBackendPlugin::create(QDeclarativeVideoOutput *parent)
{
    gst_init(nullptr, nullptr);
    return new MarbleVideoBackend(parent);
}
