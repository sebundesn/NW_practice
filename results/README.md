# 実験結果

`verify.sh` などの出力を、そのまま保存しておく場所。

- ファイル名は「段階-内容-日付.txt」。例: `stage3-verify-20261222.txt`、`stage3-failover-20261222.txt`
- 上書きせず、試すたびに新しいファイルを足す（前の結果と比べられるように）
- 要点は各段階のREADMEの「記録」に書き、ここのファイルへのリンクを貼る

保存のしかた（段階3の例）:
```bash
cd ~/NW_practice/stage3-dmz
./verify.sh | tee ../results/stage3-verify-$(date +%Y%m%d).txt
```
