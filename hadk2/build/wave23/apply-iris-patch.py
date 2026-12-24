#!/usr/bin/env python3
"""Apply Wave 23 qcom-iris PAS lifecycle + system-error + null-IOVA fixes and emit unified diff."""
import difflib
from pathlib import Path
import sys


def apply_and_diff(root: Path, rel: str, edits: list[tuple[str, str]]) -> str:
    p = root / rel
    old = p.read_text()
    new = old
    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f"{rel}: expected 1 occurrence of target, found {cnt}:\n{target[:160]}"
        new = new.replace(target, repl, 1)
    p.write_text(new)
    return "".join(
        difflib.unified_diff(
            old.splitlines(keepends=True),
            new.splitlines(keepends=True),
            fromfile=f"a/drivers/media/platform/qcom/iris/{rel}",
            tofile=f"b/drivers/media/platform/qcom/iris/{rel}",
        )
    )


def main():
    iris_dir = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])

    parts = []

    # 1. iris_core.h: track PAS metadata context across load -> auth_and_reset -> release
    parts.append(
        apply_and_diff(
            iris_dir,
            "iris_core.h",
            [
                (
                    "struct iris_core {",
                    "struct qcom_scm_pas_context;\n\nstruct iris_core {",
                ),
                (
                    "\tstruct iris_arp_pool\t\t\tarp;\n};",
                    "\tstruct iris_arp_pool\t\t\tarp;\n\tstruct qcom_scm_pas_context\t\t*pas_ctx;\n};",
                ),
            ],
        )
    )

    # 2. iris_firmware.c: use devm_qcom_scm_pas_context_alloc + qcom_mdt_pas_load + safe metadata release
    parts.append(
        apply_and_diff(
            iris_dir,
            "iris_firmware.c",
            [
                (
                    """static int iris_load_fw_to_memory(struct iris_core *core, const char *fw_name)
{
\tconst struct firmware *firmware = NULL;
\tstruct device *dev = core->dev;
\tstruct resource res;
\tphys_addr_t mem_phys;
\tsize_t res_size;
\tssize_t fw_size;
\tvoid *mem_virt;
\tint ret;

\tif (strlen(fw_name) >= MAX_FIRMWARE_NAME_SIZE - 4)
\t\treturn -EINVAL;

\tret = of_reserved_mem_region_to_resource(dev->of_node, 0, &res);
\tif (ret)
\t\treturn ret;

\tmem_phys = res.start;
\tres_size = resource_size(&res);

\tret = request_firmware(&firmware, fw_name, dev);
\tif (ret)
\t\treturn ret;

\tfw_size = qcom_mdt_get_size(firmware);
\tif (fw_size < 0 || res_size < (size_t)fw_size) {
\t\tret = -EINVAL;
\t\tgoto err_release_fw;
\t}

\tmem_virt = memremap(mem_phys, res_size, MEMREMAP_WC);
\tif (!mem_virt) {
\t\tret = -ENOMEM;
\t\tgoto err_release_fw;
\t}

\tret = qcom_mdt_load(dev, firmware, fw_name,
\t\t\t    IRIS_PAS_ID, mem_virt, mem_phys, res_size, NULL);

\tmemunmap(mem_virt);
err_release_fw:
\trelease_firmware(firmware);

\treturn ret;
}

int iris_fw_load(struct iris_core *core)
{
\tconst struct tz_cp_config *cp_config;
\tconst char *fwpath = NULL;
\tint i, ret;

\tret = of_property_read_string_index(core->dev->of_node, "firmware-name", 0,
\t\t\t\t\t    &fwpath);
\tif (ret)
\t\tfwpath = core->iris_firmware_desc->fwname;

\tret = iris_load_fw_to_memory(core, fwpath);
\tif (ret) {
\t\tdev_err(core->dev, "firmware download failed\\n");
\t\treturn -ENOMEM;
\t}

\tret = qcom_scm_pas_auth_and_reset(IRIS_PAS_ID);
\tif (ret)  {
\t\tdev_err(core->dev, "auth and reset failed: %d\\n", ret);
\t\treturn ret;
\t}""",
                    """static void iris_fw_release_metadata(struct iris_core *core, bool shutdown_first)
{
\tint ret;

\tif (!core->pas_ctx || !core->pas_ctx->ptr)
\t\treturn;

\tif (shutdown_first) {
\t\tret = qcom_scm_pas_shutdown(IRIS_PAS_ID);
\t\tif (ret) {
\t\t\t/*
\t\t\t * Never hand a metadata page back to Linux CMA if TZ
\t\t\t * did not confirm shutdown; touching an XPU-locked
\t\t\t * page later triggers a synchronous external abort.
\t\t\t */
\t\t\tdev_err(core->dev,
\t\t\t\t"pas shutdown failed (%d); retaining metadata buffer\\n",
\t\t\t\tret);
\t\t\tcore->pas_ctx->ptr = NULL;
\t\t\treturn;
\t\t}
\t}

\tqcom_scm_pas_metadata_release(core->pas_ctx);
}

static int iris_load_fw_to_memory(struct iris_core *core, const char *fw_name)
{
\tconst struct firmware *firmware = NULL;
\tstruct device *dev = core->dev;
\tstruct resource res;
\tphys_addr_t mem_phys;
\tsize_t res_size;
\tssize_t fw_size;
\tvoid *mem_virt;
\tint ret;

\tif (strlen(fw_name) >= MAX_FIRMWARE_NAME_SIZE - 4)
\t\treturn -EINVAL;

\tret = of_reserved_mem_region_to_resource(dev->of_node, 0, &res);
\tif (ret)
\t\treturn ret;

\tmem_phys = res.start;
\tres_size = resource_size(&res);

\tif (!core->pas_ctx) {
\t\tcore->pas_ctx = devm_qcom_scm_pas_context_alloc(dev, IRIS_PAS_ID,
\t\t\t\t\t\t\t\tmem_phys, res_size);
\t\tif (IS_ERR(core->pas_ctx)) {
\t\t\tret = PTR_ERR(core->pas_ctx);
\t\t\tcore->pas_ctx = NULL;
\t\t\treturn ret;
\t\t}
\t} else if (core->pas_ctx->ptr) {
\t\tiris_fw_release_metadata(core, true);
\t}

\tret = request_firmware(&firmware, fw_name, dev);
\tif (ret)
\t\treturn ret;

\tfw_size = qcom_mdt_get_size(firmware);
\tif (fw_size < 0 || res_size < (size_t)fw_size) {
\t\tret = -EINVAL;
\t\tgoto err_release_fw;
\t}

\tmem_virt = memremap(mem_phys, res_size, MEMREMAP_WC);
\tif (!mem_virt) {
\t\tret = -ENOMEM;
\t\tgoto err_release_fw;
\t}

\tret = qcom_mdt_pas_load(core->pas_ctx, firmware, fw_name, mem_virt, NULL);
\tif (ret)
\t\tiris_fw_release_metadata(core, true);

\tmemunmap(mem_virt);
err_release_fw:
\trelease_firmware(firmware);

\treturn ret;
}

int iris_fw_load(struct iris_core *core)
{
\tconst struct tz_cp_config *cp_config;
\tconst char *fwpath = NULL;
\tint i, ret;

\tret = of_property_read_string_index(core->dev->of_node, "firmware-name", 0,
\t\t\t\t\t    &fwpath);
\tif (ret)
\t\tfwpath = core->iris_firmware_desc->fwname;

\tret = iris_load_fw_to_memory(core, fwpath);
\tif (ret) {
\t\tdev_err(core->dev, "firmware download failed: %d\\n", ret);
\t\treturn ret;
\t}

\tret = qcom_scm_pas_auth_and_reset(IRIS_PAS_ID);
\tif (ret)  {
\t\tdev_err(core->dev, "auth and reset failed: %d\\n", ret);
\t\tiris_fw_release_metadata(core, true);
\t\treturn ret;
\t}

\tiris_fw_release_metadata(core, false);""",
                ),
                (
                    """int iris_fw_unload(struct iris_core *core)
{
\treturn qcom_scm_pas_shutdown(IRIS_PAS_ID);
}""",
                    """int iris_fw_unload(struct iris_core *core)
{
\tint ret;

\tret = qcom_scm_pas_shutdown(IRIS_PAS_ID);
\tif (core->pas_ctx && core->pas_ctx->ptr) {
\t\tif (!ret) {
\t\t\tqcom_scm_pas_metadata_release(core->pas_ctx);
\t\t} else {
\t\t\tdev_err(core->dev,
\t\t\t\t"fw unload shutdown failed (%d); retaining metadata buffer\\n",
\t\t\t\tret);
\t\t\tcore->pas_ctx->ptr = NULL;
\t\t}
\t}

\treturn ret;
}""",
                ),
            ],
        )
    )

    # 3. iris_hfi_gen2_response.c: protect state update under core->lock and wake waiting vb2 queues
    parts.append(
        apply_and_diff(
            iris_dir,
            "iris_hfi_gen2_response.c",
            [
                (
                    """\tcore->state = IRIS_CORE_ERROR;

\tmutex_lock(&core->lock);
\tlist_for_each_entry(instance, &core->instances, list)
\t\tiris_inst_change_state(instance, IRIS_INST_ERROR);
\tmutex_unlock(&core->lock);""",
                    """\tmutex_lock(&core->lock);
\tcore->state = IRIS_CORE_ERROR;
\tlist_for_each_entry(instance, &core->instances, list) {
\t\tiris_vb2_queue_error(instance);
\t\tiris_inst_change_state(instance, IRIS_INST_ERROR);
\t}
\tmutex_unlock(&core->lock);""",
                ),
            ],
        )
    )

    # 4. iris_hfi_gen2_command.c: guard against null IOVA buffer submission (prevents SMMU iova=0x0 fault)
    parts.append(
        apply_and_diff(
            iris_dir,
            "iris_hfi_gen2_command.c",
            [
                (
                    """static int iris_hfi_gen2_session_queue_buffer(struct iris_inst *inst, struct iris_buffer *buffer)
{
\tstruct iris_inst_hfi_gen2 *inst_hfi_gen2 = to_iris_inst_hfi_gen2(inst);
\tstruct iris_hfi_buffer hfi_buffer;
\tu32 port;
\tint ret;

\tiris_hfi_gen2_get_buffer(inst->domain, buffer, &hfi_buffer, !inst->core->iris_platform_data->no_opb);""",
                    """static int iris_hfi_gen2_session_queue_buffer(struct iris_inst *inst, struct iris_buffer *buffer)
{
\tstruct iris_inst_hfi_gen2 *inst_hfi_gen2 = to_iris_inst_hfi_gen2(inst);
\tstruct iris_hfi_buffer hfi_buffer;
\tu32 port;
\tint ret;

\tif (!buffer->device_addr) {
\t\tdev_warn_ratelimited(inst->core->dev,
\t\t\t\t     "refusing to queue buffer type %d with null device_addr\\n",
\t\t\t\t     buffer->type);
\t\treturn -EINVAL;
\t}

\tiris_hfi_gen2_get_buffer(inst->domain, buffer, &hfi_buffer, !inst->core->iris_platform_data->no_opb);""",
                ),
            ],
        )
    )

    patch_out.parent.mkdir(parents=True, exist_ok=True)
    patch_out.write_text("".join(parts))
    print(f"Wrote {patch_out} ({len(''.join(parts))} bytes)")


if __name__ == "__main__":
    main()
