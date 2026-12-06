# TaskLine 云端同步服务（Cloudflare Workers + KV）

免费额度：**100,000 次请求/天**，无需买服务器、自带 HTTPS 域名，支持多用户按口令 SHA-256 隔离存储。

## 30 秒部署命令

```bash
cd cloud_worker
npx wrangler login
npx wrangler kv namespace create TASKLINE_KV
# 把输出的 id 填入 wrangler.toml 的 id 字段
npx wrangler deploy
```

部署完成后会得到类似 `https://taskline-cloud-sync.<你的子域>.workers.dev` 的永久地址：
1. 在电脑端采集器设置页面填入该地址 + 自定义同步口令（至少 6 位）；
2. 在 iPhone 网页 App 点击设置（或打开电脑端生成的配对链接）填入相同地址与口令即可外网随时双向同步。
