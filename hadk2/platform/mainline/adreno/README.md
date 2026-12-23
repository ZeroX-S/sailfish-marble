# marble 原厂 GPU 型号回归

[实机对照和限制](../../../../../work/marble-mainline/adreno-20261220/RESULT.md) · [实际中断与退役](../../../../../work/marble-mainline/adreno-20261220/metrics.json)

从仓库根目录使用已存的两份实机记录、原厂设备树和当前驱动头文件。这个入口只验证文件。

~~~sh
D=work/marble-mainline/adreno-20261220
S=platforms/xiaomi/marble-sailfish/mainline/adreno
set -eo pipefail
nice -n 19 python3 -B "$S/board.py" "$D" | cmp - "$D/device-tree.json"
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/metrics.json"
~~~

[设备核对](check-board.sh)记录板级信息、库的身份和常驻进程。新采样先核对原启动编号、锁屏状态和驱动版本。仅用已经绑定的 phone.py。用 [build_client.py](build_client.py) 的新 buildN 目录在手机内存中一次编译一个探针。用 [draw.py](draw.py) 生成 model 或 panel 事务，配合同一客户端经已有 upload-probe.py 发送。该事务只允许旧版 Adreno730v3 且设备树缺少型号的手机，用于复现本轮问题。新内核应直接读取真实型号，不能复用这个对照伪装验收。

[model.c](model.c) 只对测试进程中指定的 Adreno 库使用 libhybris 回调。生产修正在设备树。没有全局库替换或写寄存器的代码。当前工程包、物理引导和正在运行的桌面必须分开记录。
