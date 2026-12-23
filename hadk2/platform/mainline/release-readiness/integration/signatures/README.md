# Sailfish 5.3.0.26 发布来源核对

[结果](../../../../../../../work/marble-mainline/signatures-20261219/RESULT.md) · [空根安装](../standalone/README.md)

[脚本](pinned.sh)只取手机已安装的 Jolla 发布公钥信息。[核验](recheck.sh)在临时密钥目录中验证已固定主密钥指纹、四个仓库的独立签名和篡改对照。没有向手机或用户钥匙串增加公钥。保存的 GnuPG 记录可供离线比对。

在仓库根运行轻量复核，读取签名回执、四个索引和包头。它不重新执行 GnuPG 或读取整份测试盘。

~~~sh
J=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration
W=work/marble-mainline
bash "$J/replay-layout.sh"
~~~

完整离线档案复核使用 [complete.py](complete.py)，读取全部已选包并复算长度、摘要和包头。它不下载文件。需要独立复验仓库签名时，在已准备好 GnuPG 和 GNU sha256sum 的 Linux 环境中从证据目录运行 recheck.sh all。当前构建虚拟机保持关闭。

~~~sh
python3 -B "$J/signatures/complete.py" "$W/signatures-20261219" | cmp - "$W/signatures-20261219/complete.json"
~~~

[catalog.py](catalog.py)根据固定版本及仓库路径核对原始 repomd.xml、压缩与未压缩索引，再与整合清单和手机清单逐项匹配。[materialize.py](materialize.py)在默认模式只读本地包。--fetch 才会请求已固定的输入并调用 Linux 签名检查。[两个 OBS 包](fetch-obs.py)只获得索引和文件校验，独立签名来源仍待解决。应用商店、OTA、单个历史签名和私有包签名均未验收。
