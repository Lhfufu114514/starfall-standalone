# 邮件、公告与兑换码

跟进 [#45](https://github.com/luckyking232/starfall-standalone/issues/45) 的 T19。邮件读写在本地存档内完成，附件统一走 T03 钱包；公告与兑换码没有原版协议，这里只提供本地数据入口。

## 消息面

| 原版消息 | 行为 |
| --- | --- |
| `GetAllMailsReq` | 返回 `mailSeq` 与当前未过期邮件；`mailSeq` 在标已读、领取、删除、新建时递增 |
| `MarkMailReadReq` | 首次标记已读并递增序号，重复调用返回原结果 |
| `FetchMailAttachmentReq` | `mailUid>0` 单领，`mailUid=0` 全领；只领未过期且未领取的附件 |
| `DeleteMailReq` | 可删除且附件已领取（或没有附件）才能删除 |
| `UseExchangeCodeReq` | 离线固定集合，比较时忽略大小写，同一存档只能使用一次 |

写入口都经 `Bootstrap` 的 `write` 注册：`draft`、`request`、`session`、`allocate`、`now` 与原事务回执语义一致。附件发放与邮件状态在同一笔 `session:transact` 中提交，失败回滚。

`mailSeq=0` 在原客户端表示全量拉取；旧的 `emptyReads` 里恒返回空列表的 `GetAllMailsReq`/`GetAllNoticesReq` 已从 `StandaloneBootstrap.lua` 移除，改由本模块应答。

## 存档字段

`profile.mail` 随新档种子写入，旧档没有该字段时按空邮件处理，首次写入时创建。

```
{ schema = 1, mailSeq = 3, nextUid = 4, usedCodes = {}, mails = { ... } }
```

每封邮件保存 `mailUid`、`globalSeq`、`sendStamp`、`expireStamp` 以及可选的 `identify`、`title`、`senderName`、`content`、`attachment`、`canDelete`、`fetched`、`read`、`cliParse`、`canPrior` 和三个 params 数组。`attachment` 是 `type:itemId:count` 用 `|` 拼成的串，与客户端读到的 `ItemTuple` 形式一致。

## 新档种子

`config/local-seed.json` 写入三封邮件：

- 欢迎信：未读、不可删除，附件 `1:21000001:1500|1:21000004:80`（欧泊、理性）
- 使用说明：未读、可删除、无附件
- 过期礼物：`expireStamp=1`，列表不返回，也不能领取

这些邮件只用于本轮本地验证，不代表原版运营邮件内容。

## 公告与兑换码

- 公告没有对应的 protobuf 消息；原客户端 `NoticeService` 用 HTTP 读取结构化公告。本模块把 `NoticeService.GetAllNoticesReq` 指向本地的 `GetAllMailsRsp(Mail.notices(), ...)`，返回值形状与原服务一致：`normals` 两条、`drafts` 空。
- 兑换码目前是模块内固定集合 `STARFALL` / `GIRLCAFE` / `CAFE2026`，按 `1:itemId:count` 的附件串发放；没有从服务端兑换。
- `UseExchangeCodeReq` 是协议内消息（原「兑换码」输入框），本轮按离线集合应答并记录 `usedCodes`。

## 错误码

`StandaloneBootstrap.lua` 的 `storageMessages` 新增了 `MAIL_NOT_EXIST`、`MAIL_EXPIRED`、`MAIL_ALREADY_FETCHED`、`MAIL_NO_ATTACHMENT`、`MAIL_NOT_FETCHED`、`MAIL_CANNOT_DELETE`、`MAIL_UID_EXHAUSTED`、`INVALID_MAIL`、`EXCHANGE_CODE_INVALID`、`EXCHANGE_CODE_USED` 的中文说明。

## 验证

```sh
python -m pytest -q tests/test_packed_runtime.py tests/test_packed_store.py
python -m pytest -q tests/test_runtime.py
```

`tests/lua/mail_test.lua` 覆盖：过期过滤、已读幂等、单领/全领、已领、无附件、删除约束、兑换码大小写/重复/未知、`Mail.send` 新建与非法附件、`Mail.valid` 拒绝重复 UID。该用例已加入 `tests/test_packed_runtime.py` 的模块测试参数。

**证据等级**：服务端跑通（Lua 模块单测 + 既有运行时回归）。尚未做原版客户端窗口验证或真机复测；公告入口和兑换码界面的最终表现仍待实机确认。
