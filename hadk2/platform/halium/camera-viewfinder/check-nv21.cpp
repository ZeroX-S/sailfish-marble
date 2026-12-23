// Exercise the same pad, event handling and frame queue used by the Qt backend.
#include "marblevideobackend.cpp"

#include <cassert>
#include <cstdio>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    assert(argc == 3);
    QPluginLoader plugin(QString::fromLocal8Bit(argv[1]));
    QPluginLoader stock(QString::fromLocal8Bit(argv[2]));
    assert(qobject_cast<QDeclarativeVideoBackendFactoryInterface *>(plugin.instance()));
    assert(qobject_cast<QDeclarativeVideoBackendFactoryInterface *>(stock.instance()));
    std::printf("qt_plugin_factories=pass|qt=%s\n", qVersion());
    gst_init(&argc, &argv);
    gchar *version = gst_version_string();
    std::printf("runtime=%s\n", version);
    g_free(version);

    auto *sink = static_cast<MarbleVideoSink *>(g_object_new(marble_video_sink_get_type(), nullptr));
    auto *element = GST_ELEMENT(sink);
    auto *input = GST_BASE_SINK_PAD(sink);
    gst_object_ref_sink(sink);
    g_object_set(sink, "sync", FALSE, "async", FALSE, nullptr);
    sink->state->receiver = &app;
    assert(gst_element_set_state(element, GST_STATE_PLAYING) == GST_STATE_CHANGE_SUCCESS);

    GstPad *upstream = gst_pad_new("preview", GST_PAD_SRC);
    assert(gst_pad_set_active(upstream, TRUE));
    assert(gst_pad_link(upstream, input) == GST_PAD_LINK_OK);

    GstCaps *caps = gst_caps_from_string(
        "video/x-raw,format=NV21,width=1600,height=1200,framerate=30/1");
    assert(gst_pad_query_accept_caps(input, caps));

    for (const int orientation : {90, 270}) {
        assert(gst_pad_push_event(upstream, gst_event_new_stream_start(
            orientation == 90 ? "rear" : "front")));
        assert(gst_pad_push_event(upstream, gst_event_new_caps(caps)));
        GstSegment segment;
        gst_segment_init(&segment, GST_FORMAT_TIME);
        assert(gst_pad_push_event(upstream, gst_event_new_segment(&segment)));
        const quint64 generation = sink->state->generation;
        assert(!sink->state->latest);
        GstBuffer *untagged = gst_buffer_new_allocate(nullptr, 2880000, nullptr);
        assert(gst_pad_push(upstream, untagged) == GST_FLOW_OK);
        assert(!sink->state->latest);
        assert(gst_pad_push_event(upstream, gst_event_new_tag(gst_tag_list_new(
            GST_TAG_IMAGE_ORIENTATION, orientation == 90 ? "rotate-90" : "rotate-270", nullptr))));

        for (unsigned i = 0; i < 30; ++i) {
            GstBuffer *buffer = gst_buffer_new_allocate(nullptr, 2880000, nullptr);
            const guint8 chroma[] = {static_cast<guint8>(160 + i), 64};
            assert(gst_buffer_fill(buffer, 1920000, chroma, sizeof(chroma)) == sizeof(chroma));
            GST_BUFFER_PTS(buffer) = gst_util_uint64_scale(i, GST_SECOND, 30);
            GST_BUFFER_DURATION(buffer) = GST_SECOND / 30;
            assert(gst_pad_push(upstream, buffer) == GST_FLOW_OK);
            const auto frame = sink->state->latest;
            assert(frame && frame->orientation == orientation && frame->generation > generation);
            if (i == 0) {
                MarbleVideoNode node(nullptr);
                const QRectF bounds(0, 0, 1200, 1600);
                const auto *vertices = node.geometry()->vertexDataAsTexturedPoint2D();
                const bool ninety = orientation == 90;
                const float leftU = ninety ? 0 : 1;
                const float leftV = ninety ? 1 : 0;
                node.setFrameGeometry(bounds, 0, *frame, false);
                assert(vertices[0].tx == leftU && vertices[0].ty == leftV);
                assert(vertices[1].tx == 1 - leftU && vertices[1].ty == leftV);
                assert(vertices[2].tx == leftU && vertices[2].ty == 1 - leftV);
                assert(vertices[3].tx == 1 - leftU && vertices[3].ty == 1 - leftV);
                assert(previewRotationForPosition(QCamera::BackFace) == 180);
                assert(previewRotationForPosition(QCamera::FrontFace) == 0);
                assert(previewRotationForPosition(QCamera::UnspecifiedPosition) == 0);
                for (const int output : {0, 90, 180, 270}) {
                    node.setFrameGeometry(bounds, output, *frame, false, 0);
                    std::array<QPointF, 4> before;
                    for (int v = 0; v < 4; ++v)
                        before[v] = QPointF(vertices[v].tx, vertices[v].ty);
                    node.setFrameGeometry(bounds, output, *frame, false,
                                          previewRotationForPosition(QCamera::BackFace));
                    for (int v = 0; v < 4; ++v) {
                        assert(vertices[v].tx == 1 - before[v].x());
                        assert(vertices[v].ty == 1 - before[v].y());
                    }
                }
                std::printf("rear_preview_half_turn=pass|tag=%d|output_orientations=4|front_correction=0\n", orientation);
                node.setFrameGeometry(bounds, 0, *frame, true);
                assert(vertices[0].tx == leftU && vertices[0].ty == 1 - leftV);
                assert(vertices[2].tx == leftU && vertices[2].ty == leftV);
                node.setFrameGeometry(bounds, orientation, *frame, false);
                assert(vertices[0].tx == 0 && vertices[0].ty == 0);
                assert(vertices[3].tx == 1 && vertices[3].ty == 1);
                const Frame flipped(frame->buffer, frame->info, orientation, true);
                node.setFrameGeometry(bounds, orientation, flipped, true);
                assert(vertices[0].tx == 1 && vertices[0].ty == 1);
                assert(vertices[3].tx == 0 && vertices[3].ty == 0);
                std::printf("nv21_uv_geometry=pass|tag=%d|front_mirror=pass|output_rotation=pass\n",
                            orientation);
            }
            GstVideoFrame mapped;
            assert(gst_video_frame_map(&mapped, &frame->info, frame->buffer, GST_MAP_READ));
            const auto *vu = static_cast<const guint8 *>(GST_VIDEO_FRAME_PLANE_DATA(&mapped, 1));
            assert(vu[0] == chroma[0] && vu[1] == chroma[1]);
            gst_video_frame_unmap(&mapped);
        }
        std::printf("synthetic_nv21=pass|orientation=%d|frames=30|size=1600x1200|chroma=VU\n",
                    orientation);
    }

    {
        GstVideoInfo info;
        gst_video_info_set_format(&info, GST_VIDEO_FORMAT_NV21, 16, 16);
        GstBuffer *buffer = gst_buffer_new_allocate(nullptr, info.size, nullptr);
        FramePtr owned(new Frame(buffer, info, 90, false));
        gst_buffer_unref(buffer);
        QWeakPointer<const Frame> weak(owned);
        MarbleVideoNode node(nullptr);
        node.setFrame(owned);
        owned.clear();
        assert(!weak.isNull());
        node.freezeFrame();
        assert(weak.isNull());
        assert(!node.hasTexture());
        SinkState independent;
        assert(independent.serial != sink->state->serial);
        std::printf("transition_cpu_buffer_release=pass|independent_stream_serial=pass\n");
    }

    gst_caps_unref(caps);
    gst_pad_unlink(upstream, input);
    gst_pad_set_active(upstream, FALSE);
    gst_object_unref(upstream);
    gst_element_set_state(element, GST_STATE_NULL);
    gst_object_unref(sink);
}
