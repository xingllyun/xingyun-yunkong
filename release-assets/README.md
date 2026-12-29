# release-assets

用于存放随 GitHub Release 一起上传的额外附件。`release.yml` 会在打 `v*` 标签时自动收集这里的文件。

```
release-assets/
  safe-apps/    # 额外安全 APP 安装包（按版本命名，如 SafeApp-v1.0.0.ipa）
  android/      # 额外安卓 APK（如 XingYunAssistant-v1.0.0.apk）
```

说明：

- 只有 `safe-apps/` 与 `android/*.apk` 下的实际文件会被收集；`.gitkeep`、`README.md` 等说明文件不会进入 Release。
- 文件较大时建议使用 Git LFS，或直接在 GitHub Release 页面手动拖入，避免把大文件反复写入仓库历史。
- 额外附件同样会计算 SHA256 并写入 `XingYunYunKong-v{version}-checksums.txt`。
- 请确保放入的附件来源合法、可分发，并自行承担相应责任。
