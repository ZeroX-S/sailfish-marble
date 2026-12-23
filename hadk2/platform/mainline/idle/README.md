# Marble 7.2.8 实机增量修正

[实际结果和限制](../../../../../work/marble-mainline/live-graphics-20261219/RESULT.md) · [项目清单](../../../../../docs/marble-v9-parity-plan.md)

[后续 Qt 更新及恢复顺序](../light/README.md)优先。下文恢复入口对应这次更新之前的包头。

## 复核

在仓库根目录下运行。第一组检查只读取归档。第二组只核对已绑定手机的当前状态。归档以设备启动编号区分，旧编号禁止用于新启动。检查时以进程映射为准，RPM 版本仅代表磁盘状态。

~~~sh
source .codex-private-recovery/marble-current-paths.sh
D19=$W/live-graphics-20261219
S19=$P/idle
python3 -B "$S19/check.py" "$D19" | cmp - "$D19/verified.json"
python3 -B "$I/phone.py" "$S19/health.sh" --seconds 30 --log "marble-health-$(date +%Y%m%d-%H%M%S).log"
~~~

[激活前后的 SensorFW](sensor-service.sh)与[硬件清单](inventory-activate.sh)分开验证。更新仅在已确认的 7.2.8、std19、Sailfish OS 5.3.0.26 上试验过。[测试客户端](sensor-exercise.py)由已核对的 ARM64 产物生成。光感临时请求使用普通用户单独的 standbyOverride，结束时取消并释放会话。面板观察 [panel-watch.sh](panel-watch.sh) 无显示控制。锁屏点亮测试需要单独选择 locked-cycle，维护锁定状态，遇到其他活动时交由系统正常息屏。没有获取用户画面。通过 [region.py](region.py) 在手机临时内存环境单任务编译图形探针。修正版 Mesa 仅用于对照，[子表面试验](sync-run.py)在原生窗口尺寸不匹配时返回 26。Kopper 补丁以原始 26.1.0 加项目既有的 [Wayland 补丁](../../mesa-wayland-kopper-no-render-node.patch)为基线，未加入日用构建。

## 回退边界

[reverse.sh](reverse.sh) 只在临时根进行回退演练，使用 upload-probe.py 传输归档的 reverse.tar。生产系统仍保留修正。以下是本次启动的逐步恢复入口，需按反向顺序检查每一步，运行中的桌面、IMS、MCE、音频进程或启动编号变化后需重新检查环境。不要以旧的脚本替换绑定信息。

1. 用 [hybris-live.py](hybris-live.py) 的 restore 模式生成脚本，输入 hybris-full-20261219/hybris-trial.tar，通过 upload-probe.py 执行六包联动降级。原版预期回到 20/21，五处 gralloc 独立解析问题随之恢复。verify 模式仅检查候选并对回退做模拟事务。两个模式均不重启桌面。
2. 通过 upload-probe.py 传输 hybris-full-20261219/egl2 中的原始 RPM 和归档 egl-undo.sh，仅删除包管理的 EGL 链接。原厂辅助库保持原样。此后原版的单行加载告警会恢复。
3. 用 phone.py 执行由 [inventory-run.py](inventory-run.py) 生成的 undo 事务，再执行归档 restore-sensor.sh。该脚本仅对当前启动屏蔽光感绑定并重新启动 SensorFW，以便回到原始通道。撤销新清单前不能先降级光感包。
4. 用 [light.py](light.py) 的 downgrade 模式、未用的 alsN 输出目录和当前 phone-binding.json，恢复原 0.15.3-1 包并让 systemd 重新读取配置。它原有的下次启动绑定仍然存在。
5. 仅在旧轮询器仍运行且规则一致时，可用 [stage.py](stage.py) 的 undo 事务删除 IMS 覆盖包并重读配置。不会重启网络。若已有新服务进程，停止使用当前恢复入口。
6. 媒体链接与 RPM 分开。此前 first-boot-20261219 的 restore.sh 有单独的包清单、链接归属和挂载状态保护。恢复会重新引入未完成的启动任务。

实机包的独立升级与私有根的撤销覆盖不同场景，仍需另行完成整机物理回退。当前启动没有批准重新启动设备、切换槽位、替换系统合成器、关闭音频诊断应用或改变音频。
