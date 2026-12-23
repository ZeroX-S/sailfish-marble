obj-m := marble-imx355-id-overlay.o
marble-imx355-id-overlay-y := apply-overlay.o

targets += enable-imx355.dtbo enable-imx355.h

DTC ?= dtc
MARBLE_CAMERA_DTS ?= enable-imx355.dtso
quiet_cmd_camera_dtbo = DTC     $@
      cmd_camera_dtbo = $(DTC) -@ -i $(src) -I dts -O dtb -o $@ $<

$(obj)/enable-imx355.dtbo: $(src)/$(MARBLE_CAMERA_DTS) $(src)/enable-imx355.dtso FORCE
	$(call if_changed,camera_dtbo)

quiet_cmd_overlay_header = EMBED   $@
      cmd_overlay_header = (printf 'static const unsigned char overlay[] __initconst = {\n'; \
                           od -An -v -tx1 $< | sed -E 's/([0-9a-f]{2})/0x\1,/g'; \
                           printf '};\n') > $@

$(obj)/enable-imx355.h: $(obj)/enable-imx355.dtbo FORCE
	$(call if_changed,overlay_header)

$(obj)/apply-overlay.o: $(obj)/enable-imx355.h
