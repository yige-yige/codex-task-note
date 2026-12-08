# 受邀试用服务

客户端随邀请包取得独立的可撤销试用身份。收件人选择「AI摘要设置 → 使用试用额度 → 保存」后，中断后重新开始工作且有可核实结果时才请求摘要。安装包不含百炼密钥。每个邀请包发给一位用户，转发同一个包会共用该用户的额度。个人模式沿用原来的北京百炼钥匙串项，连接测试使用合成样例。公共安装包也支持导入负责人私下提供的独立邀请文件。

## 配置服务

在负责人控制的主机运行 Python 3.9 或更新版本。把北京百炼普通 API Key 配置到服务进程的秘密环境变量 `DASHSCOPE_API_KEY`。服务固定调用北京地域的 `qwen3.5-flash`。生产环境使用进程管理器注入密钥。数据库放在受限目录，停止服务后可备份，重启时指定同一个绝对路径。

以下命令在仓库根目录运行。按量预算以微元人民币记录，1 元等于 1,000,000 微元。先把输入、输出价格上界设成该账号适用的每百万 token 最高人民币价格。示例里的预算是一个项目累计上限，跨重启保留。调高或调低上限均保留既有用量。

```sh
umask 077
mkdir -p "$HOME/pilot-ledger"
ledger="$HOME/pilot-ledger/pilot.sqlite"
python3 TrialService/proxy.py --db "$ledger" configure --budget-micros 1000000 --concurrency 2 --input-rate "$INPUT_RATE" --output-rate "$OUTPUT_RATE"
python3 TrialService/proxy.py --db "$ledger" serve --port 8764
```

同机 HTTPS 反向代理将 `POST /v1/summary` 转发到 `127.0.0.1:8764`，将请求体上限设为 8 KiB，禁用请求正文和 Authorization 请求头日志。配置属于自己的域名及有效 TLS 证书后，再签发分发邀请。示例 Caddy 配置如下。

```
pilot.example.org {
    handle /v1/summary {
        request_body {
            max_size 8192
        }
        reverse_proxy 127.0.0.1:8764
    }
}
```

## 发出、暂停和撤销邀请

在可以访问该数据库的服务端签发邀请。将生成的邀请文件私下交给构建机，切勿提交到 Git。每个邀请使用不同名称，以下示例的个人总限额为 10 次。签名身份用钥匙串中的完整 Developer ID Application 名称。

```sh
python3 TrialService/proxy.py --db "$ledger" invite pilot-01 --quota 10 --url https://pilot.example.org --out "$HOME/pilot-ledger/pilot-01.json"
RESUME_TRIAL=1 PILOT_DISTRIBUTION=1 TRIAL_INVITATION_FILE="$HOME/pilot-ledger/pilot-01.json" DEVELOPER_ID_APPLICATION="$SIGNING_ID" BUILD_DIR="$(mktemp -d)" ./build.sh
python3 TrialService/proxy.py --db "$ledger" usage
python3 TrialService/proxy.py --db "$ledger" pause
python3 TrialService/proxy.py --db "$ledger" resume
python3 TrialService/proxy.py --db "$ledger" revoke pilot-01
```

以后升级同一用户的邀请包时复用邀请文件、bundle ID 和 Developer ID 身份。撤销或暂停对后续请求即时生效，已经发送给模型的请求会自然结束。服务只持有身份哈希，客户端只持有其自己的邀请身份。

## 计量与故障

- SQLite 写事务先预留个人次数、并发位和项目预算，再发起一次供应商请求。相同身份和轮次的重复请求复用已完成的结果。正在处理的重复请求返回忙，身份撤销后也不能读取缓存。
- 单次最多 6 条结果证据，限 180 个输出 token，关闭思考。预算按输入 UTF-8 字节上界加协议余量及输出上界预留，价格使用负责人设置的上界，保守预留额与供应商账单可能不同。供应商价格或计划变化时需更新上限。
- 上游超时可能已经产生用量，该次保留预留额。代理进程意外终止后，正在执行的记录也会保留。确认同一数据库的所有工作进程已停止后，可在备份后执行 `UPDATE calls SET state='provider_error' WHERE state='running'` 回收并发位，保留预算和幂等记录，再重启服务。
- 运行日志只记录请求数、HTTP 状态和类别。幂等数据库保存请求摘要哈希和生成结果（含用于校验的少量原句），按私有数据保护。客户端在额度用尽、服务暂停或服务不可达时提示原因，任务列表继续同步。

公开版支持在「AI摘要设置 → 使用试用额度 → 导入试用邀请」中导入上面生成的单用户 JSON。每个身份单独分发。
