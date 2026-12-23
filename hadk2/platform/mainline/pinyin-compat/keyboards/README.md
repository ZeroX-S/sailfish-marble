# 笔画、拼音与输入焦点

[手机记录](../../../../../../work/marble-mainline/keyboards-20261220/RESULT.md) · [运行时处理器](MarblePinyinInputHandler.qml) · [本地查找](MarbleStroke.js) · [码表生成器](generate.py) · [键盘包](keyboard.spec)

## 复核已完成的测试

在仓库根目录执行。默认不联网、不连接手机，也不会启动虚拟机。完整检查额外调用一次单线程 Node，核对所有笔顺和通配符。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/pinyin-compat/keyboards
D=work/marble-mainline/keyboards-20261220
nice -n 19 python3 -B "$S/verify.py" "$D" --full | cmp - "$D/verified.json"
~~~

原版布局配置把拼音和简体笔画同时指向 Xt9CpInputHandler.qml。Marble 的链接继续指向同一个处理器。根据当前布局的 china_stroke 类型分发五笔画，两个拼音布局继续使用系统 TT9。候选必须同时匹配索引和文字。切换页面、普通编辑器焦点转移、禁用预测、转入隐藏输入和失焦均清理旧状态。无匹配的笔顺允许修正，回车不会直接交付原始笔画。问号在笔画页匹配一笔，在符号页按原样提交。

[固定版本的 Rime 码表](https://github.com/rime/rime-stroke/tree/f82e1d854e8bed022a743e6bbdeb798b6193ce07)提供五种笔画及不同写法。生成阶段限定 GB2312 汉字、按长度和国标码排序。精确命中优先，同码结果不做词频学习。每次最多显示 48 项。RPM 带有筛选后的原始文本码表、作者、数据来源与许可证。仅当本地没有上游文件时，generate.py 的显式 --fetch 选项会获取并核验固定数据。

## 适用范围

[编辑器](fixture.cpp)只加载临时根的 [QML 试验](Keys.qml)。以 UID 100000 启动 Qt minimal，用原版 LayoutModel、布局文件、按键、候选列表和 TT9，对两个测试 TextInput 验证提交。编辑器与输入法之间的调用由夹具提供。没有接入正常桌面输入通道，未使用真实触摸、密码、剪贴板或历史候选。100 DPI 是 minimal 后端的警告，不能从这轮试验推断实际键盘几何。

[编译](editor.py)沿用首次手机启动的独立绑定。[候选打包](keyboard_rpm.py)及[试装](trial.py)分别要求后续已核验启动和明确的 --private-build 或 --run。固定的进程、包版本和启动身份只对应这两次采样。新启动后需重新核实全部前提。生产 jolla-keyboard 的事务触发器可能重启 Maliit，故[试装](transaction.sh)只使用无会话总线的隔离内存根和独立 RPM 库，并在该临时库禁用触发器。当前工具没有生产安装入口。
