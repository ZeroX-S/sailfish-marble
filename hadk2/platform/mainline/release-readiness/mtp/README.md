# Marble 的 USB 模式候选

[对照结果](../../../../../../work/marble-mainline/mtp-20261219/RESULT.md) · [真机隔离日志](../../../../../../work/marble-mainline/mtp-20261219/phone4.log) · [验证数据](../../../../../../work/marble-mainline/mtp-20261219/verified.json)

[模式加载差异](modes.patch)仅针对已经读取完整 Marble 开发者配置后的两份同名旧配置。保留官方的 MTP、SSU、设备锁、用户身份、Sailfish 权限和应用同步。RPM 不覆盖供应商文件，不触发服务重启。[95-marble-profiles.conf](95-marble-profiles.conf)只替换 ExecStart。服务如在后续启动激活，可能影响 USB 管理连接。本次未在生产根安装。

## 复核

在项目根执行以下本地命令。第一项只检查日志和摘要，第二项只装配测试脚本文本。

~~~sh
R=platforms/xiaomi/marble-sailfish/mainline/release-readiness
D=work/marble-mainline/mtp-20261219
python3 -B "$R/mtp/verify.py" "$D" | cmp - "$D/verified.json"
python3 -B "$R/mtp/combined.py" | cmp - "$D/combined4.sh"
~~~

[inputs.py](inputs.py)使用已归档的 Sailfish OS 5.3.0.26 元数据核对 8 个开发包，只解包到独立构建根。上游 [usb-moded](https://github.com/sailfishos/usb-moded/tree/5c97987c19387f153003bb57aa722a891e868d9b) 与 [dbus-gmain](https://github.com/sailfishos-mirror/dbus-glib/tree/d42176ae4763e5288ef37ea314fe58387faf2005) 分别固定到对应提交。使用构建机的 ARM64 原生 GCC 和发行版动态库。SDK 目标缺少 6 个 pkg-config 接口，保留 [SDK 检查结果](../../../../../../work/marble-mainline/mtp-20261219/sdk-check-2.log)。不向 SDK 或手机安装开发包。

[rebuild.sh](rebuild.sh)仅使用本地上游副本、已验证开发包和既有 ARM64 Linux 构建机 marble-hadk。检验源码及子模块状态，生成新工作目录，两次独立编译、打包，核对原程序接口和包摘要。在离线根使用私有总线和无物理设备的隔离环境完成安装、卸载对照。

~~~sh
bash "$R/mtp/rebuild.sh"
~~~

[手机临时根](phone-tmp.sh)和[隔离检查](phone-view.sh)通过项目已有的启动编号绑定上传器运行。只有设备绑定、包摘要、可用内存、充电模式、服务健康和目录边界都匹配时才继续。新启动需独立绑定。生产库只做查询和 RPM 试算，临时目录在退出时清理。隔离查询仅验证 D-Bus 的模式列表与内省、策略文件输出，并没有通过真实授权、更改模式或发起文件传输。
