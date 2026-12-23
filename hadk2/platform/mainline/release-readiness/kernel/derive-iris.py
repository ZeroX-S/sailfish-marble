"""Generate a narrowly scoped VPU20 HFI2 patch from the paired Linux source."""
from pathlib import Path
import sys,difflib
root=Path(sys.argv[1])
prefix='drivers/media/platform/qcom/iris/'
def emit(f,original,candidate):
    print(''.join(difflib.unified_diff(original.splitlines(True),candidate.splitlines(True),
        'a/'+prefix+f,'b/'+prefix+f)),end='')
f='iris_hfi_gen2.c'
s=(root/f).read_text()
mark='const struct iris_firmware_data iris_hfi_gen2_vpu2_data = {'
assert s.count(mark)==1
before,after=s.split(mark)
added='''/* VPU 2.0 4v has no split OPB switch or AV1 partial-data buffer. */
static const u32 sm8450_vdec_output_config_params[] = {
	HFI_PROP_COLOR_FORMAT,
	HFI_PROP_LINEAR_STRIDE_SCANLINE,
	HFI_PROP_UBWC_STRIDE_SCANLINE,
};

static const u32 sm8450_dec_ip_int_buf_tbl[] = {
	BUF_BIN,
	BUF_COMV,
	BUF_NON_COMV,
	BUF_LINE,
};

'''
for term in ('vdec_output_config_params','dec_ip_int_buf_tbl'):
    assert after.count('sm8550_'+term)==2
    after=after.replace('sm8550_'+term,'sm8450_'+term)
emit(f,s,before+added+mark+after)
f='iris_hfi_gen2_command.c'
s=(root/f).read_text()
mark='static int iris_hfi_gen2_session_set_property('
assert s.count(mark)==1
new=s.replace(mark,'''static bool iris_vpu20_unused_dec_property(struct iris_inst *inst, u32 prop)
{
	if (inst->domain != DECODER ||
	    inst->core->iris_firmware_data != &iris_hfi_gen2_vpu2_data)
		return false;

	/* VPU20 4v supports H.264, HEVC and VP9, not AV1. */
	if (prop == HFI_PROP_AV1_DRAP_CONFIG || prop == HFI_PROP_AV1_OP_POINT)
		return true;

	/* The H.264 firmware takes the COMV buffers, but rejects the
	 * separate count property. Leave the actual buffer queue intact.
	 */
	return inst->codec == V4L2_PIX_FMT_H264 && prop == HFI_PROP_COMV_BUFFER_COUNT;
}

'''+mark)
mark='\n\n\tiris_hfi_gen2_packet_session_property(inst,\n\t\t\t\t\t      packet_type,'
assert new.count(mark)==1
new=new.replace(mark,'''\n\tif (iris_vpu20_unused_dec_property(inst, packet_type))
		return 0;
'''+mark[1:])
emit(f,s,new)
