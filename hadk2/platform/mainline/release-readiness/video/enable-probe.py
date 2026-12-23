"""Patch pinned GStreamer 1.28.6 probe guard. Do not open camera nodes."""
from pathlib import Path
p=Path('gstv4l2.c')
s=p.read_text()
mark='static gboolean\ngst_v4l2_probe_and_register'
assert s.count(mark)==1
s=s.replace(mark,'''static gboolean
marble_iris_device (const gchar *path)
{
  if (!path || !g_str_has_prefix (path, "/dev/video"))
    return FALSE;
  const gchar *index = path + 10;
  if (!*index || strspn (index, "0123456789") != strlen (index))
    return FALSE;
  gchar *entry = g_strdup_printf ("/sys/class/video4linux/video%s/name", index);
  gchar *name = NULL;
  gboolean found = g_file_get_contents (entry, &name, NULL, NULL) &&
      (g_str_equal (name, "qcom-iris-decoder\\n") ||
       g_str_equal (name, "qcom-iris-encoder\\n"));
  g_free (name);
  g_free (entry);
  return found;
}

'''+mark)
anchor='''    if (video_fd >= 0)
      close (video_fd);'''
assert s.count(anchor)==1
s=s.replace(anchor,'''    if (!marble_iris_device (it->device_path))
      continue;

'''+anchor)
anchor='    if (!GST_V4L2_IS_M2M (device_caps))'
assert s.count(anchor)==1
s=s.replace(anchor,'''    if (g_strcmp0 ((const gchar *) vcap.driver, "iris_driver"))
      continue;
'''+anchor)
p.write_text(s)
# Keep untested encoders and decoders out of autoplugging. Explicit DMA
# consumers can still negotiate DMA-only. SFOS software sinks can map NV12.
p=Path('gstv4l2videodec.c')
s=p.read_text()
mark='''  if (acquired_drm_caps) {
    if (gst_caps_is_subset (acquired_drm_caps, caps)) {'''
assert s.count(mark)==1
s=s.replace(mark,'''  if (acquired_caps && gst_caps_is_subset (acquired_caps, caps)) {
    gst_clear_caps (&acquired_drm_caps);
    goto use_acquired_caps;
  }

'''+mark)
mark='gst_element_register (plugin, type_name, GST_RANK_PRIMARY + 1,'
assert s.count(mark)==1
s=s.replace(mark,'''gst_element_register (plugin, type_name,
            g_str_equal (type_name, "v4l2h264dec") ? GST_RANK_PRIMARY + 1 : GST_RANK_NONE,''')
p.write_text(s)
p=Path('gstv4l2videoenc.c')
s=p.read_text()
assert s.count(mark)==1
p.write_text(s.replace(mark,'gst_element_register (plugin, type_name, GST_RANK_NONE,'))

# An Iris flush after EOS produces a new source-change event. Reusing the
# CAPTURE pool before the new coded header leaves the decoder waiting for
# LAST on the previous resolution even when the visible size is identical.
p=Path('gstv4l2videodec.c')
s=p.read_text()
mark='  gst_v4l2_buffer_pool_flush (self->v4l2output);'
assert s.count(mark)==1
s=s.replace(mark,'''  if (self->input_state && GST_V4L2_IS_ACTIVE (self->v4l2capture) &&
      self->v4l2output->fmtdesc &&
      self->v4l2output->fmtdesc->flags & V4L2_FMT_FLAG_DYN_RESOLUTION &&
      g_str_equal ((const gchar *) self->v4l2output->vcap.driver, "iris_driver")) {
    GST_DEBUG_OBJECT (self, "Iris: re-open decoder after queue flush");
    gst_v4l2_object_stop (self->v4l2output);
    gst_v4l2_object_stop (self->v4l2capture);
    self->wait_for_source_change = FALSE;
    self->draining = FALSE;
    if (!gst_v4l2_video_dec_close (decoder))
      return FALSE;
    return gst_v4l2_video_dec_open (decoder);
  }

'''+mark)
p.write_text(s)

# When a plain NV12 surface has been negotiated, the Iris capture queue
# already provides a CPU mapping. Avoid a pointless DMA-BUF export and
# re-map on every copy. Keep DMA-BUF consumers and explicit io-mode intact.
p=Path('gstv4l2object.c')
s=p.read_text()
mark='''      if (!V4L2_TYPE_IS_OUTPUT (v4l2object->type) &&
          gst_v4l2_object_is_dmabuf_supported (v4l2object)) {'''
assert s.count(mark)==1
s=s.replace(mark,'''      gboolean iris_linear = caps && gst_caps_get_size (caps) == 1 &&
          g_str_equal ((const gchar *) v4l2object->vcap.driver, "iris_driver") &&
          g_strcmp0 (gst_structure_get_string (gst_caps_get_structure (caps, 0),
                  "format"), "NV12") == 0 &&
          gst_caps_features_is_equal (gst_caps_get_features (caps, 0),
              GST_CAPS_FEATURES_MEMORY_SYSTEM_MEMORY);
      if (!V4L2_TYPE_IS_OUTPUT (v4l2object->type) && !iris_linear &&
          gst_v4l2_object_is_dmabuf_supported (v4l2object)) {''')
p.write_text(s)
