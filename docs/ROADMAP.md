# ロードマップ・やることリスト

架空の会社「corp.example」のネットワークを、段階を追って丸ごと作る。
**ネスペ**（設計の考え方）と **LinuC レベル1・2**（Linuxでの実装・運用）の範囲を、できるだけ多く「実際にやった」に変えるのが目的。
試験範囲との対応は [COVERAGE.md](COVERAGE.md)。

- 作業時間の目安: 1日2.5時間
- 日付は目安。遅れたら「削ってよいもの」から削る
- 状態: ✅ 完了 / 🔧 作業中・確認待ち / ⬜ これから

## 各段階の進め方（ネスペのシラバスの工程に合わせる）
1. **要件**: その段階で何を実現するか（READMEの冒頭）
2. **設計**: アドレス・経路・FWポリシー・冗長化をREADMEの表に書く
3. **構築**: clab.yml と各機器の設定ファイル
4. **テスト**: `verify.sh` で自動確認（期待=NG の項目＝「止まること」も確かめる）
5. **運用・障害**: 切り替え試験や障害訓練をして、検知と復旧の時間を測る
6. **評価・改善**: READMEの「記録」に結果・つまずき・次の改善を書く

## 全体スケジュール（目安）
| 段階 | 内容 | ディレクトリ | 目安 | 状態 |
|---|---|---|---|---|
| 1 | OSPF・BGPで2回線の冗長化 | stage1-ospf / stage1-bgp | 〜12/20 | ✅ |
| 2 | 本社LAN: VLAN・VRRP・DHCP | stage2-hq | 12/22 | 🔧 確認待ち |
| 3 | FW・NAT・DMZ・DNS・Web | stage3-dmz | 12/22〜12/27 | 🔧 設定一式あり・確認待ち |
| 2+ | L2の冗長化: STP・RSTP・LACP | stage2-hq に追加 | 12/28〜12/30 | ⬜ |
| 4 | 支社と拠点間VPN・リモートアクセス・DHCPリレー | stage4-vpn | 12/31〜1/6 | ⬜ |
| 5 | 監視・性能・QoS・障害訓練 | stage5-ops | 1/7〜1/13 | ⬜ |
| 6 | 自動化（Ansible）とCI | ansible/ ・ .github/ | 1/14〜1/21 | ⬜ |
| 7 | アカウント・認証・SSH踏み台・LDAP | stage7-auth | 1/22〜1/31 | ⬜ |
| 8 | 社内サービス: メール・プロキシ・HTTPS・負荷分散・ファイル共有 | stage8-svc | 2月前半 | ⬜ |
| 9 | IPv6デュアルスタック・ストレージとバックアップ | stage9-v6 ・ ops/ | 2月後半 | ⬜ |
| +α | AlmaLinuxのサーバ（yum・rpm・firewalld） | どこかの段階に1台 | 余裕があれば | ⬜ |

就活の本選考（1月上旬〜）で話す核は **段階2+・3・4・5**。段階6以降は面接で「次にやっていること」として話せればよい。

---

## 段階1 OSPF・BGP（✅）
- [x] OSPF（エリア0、hello/dead間隔、point-to-point）で社内の経路を作る
- [x] iBGP（ループバック同士・next-hop-self）と eBGP 2本
- [x] 主系/副系: 行きは LOCAL_PREF、帰りは AS_PATH プリペンド
- [x] リンクを切って経路が切り替わることを確認
- [ ] 切替時間を測ってREADMEに書く（`ping -i 0.2` の欠けた数）

## 段階2 本社LAN（🔧）
- [ ] 修正版で `clab deploy`、READMEの確認1〜7を実施
- [ ] `tcpdump -e -ni eth1` でVLANタグ（802.1Q）とVRRP広告を見る
- [ ] `ip neigh` で仮想MAC（00:00:5e:00:01:0a）を確認
- [ ] 記録: 「既定経路が管理NWに流れていた」問題と直し方

## 段階2+ L2の冗長化: STP・RSTP・LACP（⬜）
段階2の本社LANに足す。ネスペ午後でよく出る「L2のループ対策」と「リンクを束ねる冗長化」を、切って確かめる。
- [ ] 最初に確認: WSL2のカーネルで bonding（802.3ad）とブリッジのSTPが使えるか（check-kernel.sh に追加）
- [ ] **LACP**: cs1–sw1、cs2–sw1 を2本ずつにし、両側を bonding（`mode 802.3ad`）で束ねる
  - `cat /proc/net/bonding/bond0` でLACPの相手と各リンクの状態を見る
  - `ip -s link` で2本に振り分けられていること（ハッシュ方式 `xmit_hash_policy` による違い）を見る
  - 1本切っても通信が止まらないこと、戻すと自動で束に戻ることを確認
- [ ] **STP**: アクセススイッチ sw2 を足し、sw1–sw2 の間をループにする（2本）
  - 任意・数秒だけ: STPなしでブロードキャストストームを観察（`ip -s link` のカウンタが跳ねる）→ すぐ止める
  - ブリッジで `stp_state 1`、`bridge link` と `/sys/class/net/br0/bridge/` でルートブリッジ・ポートの状態（forwarding / blocking）を確認
  - ブリッジ優先度でルートブリッジを指定し、ブロックされるポートが変わることを確かめる
  - リンクを切って、切り替わるまでの時間を測る（STPは30〜50秒かかるはず）
- [ ] **RSTP**: mstpd を入れて同じ試験をし、切替時間をSTPと比べる（数秒になるはず）
- [ ] 設計メモ: ルートブリッジとVRRP Masterを同じ側にそろえる理由、束ねたリンク（LACP）はSTPから1本に見えること、エッジポート（PortFast）の意味
- [ ] verify.sh に bonding と STP の状態チェックを追加し、READMEの「記録」に切替時間を書く
- 削ってよい: RSTP（mstpd）、ブロードキャストストームの観察

## 段階3 FW・NAT・DMZ・DNS・Web（🔧 今ここ）
- [ ] イメージを作る（lab-server・lab-frr）、`check-kernel.sh` でOK 5行
- [ ] `clab deploy -t corp.clab.yml` → `./verify.sh` で全部OK（出力は `results/` に保存）
- [ ] `./verify.sh --failover` で主系断・VRRP切替の損失パケット数を記録
- [ ] `conntrack -L` と `tcpdump` でNATの前後を見る、`nmap` でFWの外から確認
- [ ] READMEの「記録」を埋める
- 余裕があれば: ICMPのレート制限、FWのログ（`log prefix`）を rsyslog で集める

## 段階4 支社・拠点間VPN・リモートアクセス（⬜）
- [ ] 支社ルーター r5 と支社LAN（pc3）を追加。r5 はISP(r4)にだけつながる
- [ ] **IPsec サイト間VPN**（strongSwan、IKEv2、ESP、トンネルモード、事前共有鍵→証明書）
- [ ] VPNの上で**GRE**を張り、本社と支社をOSPFでつなぐ（ルートベースVPN）
- [ ] **MTU/MSS**: ESP+GREで小さくなるMTUを計算し、`tcp mss` を調整（調整前後でcurlの挙動を比べる）
- [ ] **DHCPリレー**: 支社のpc3に本社srv1からアドレスを配る（`dhcrelay` または dnsmasq のリレー機能）
- [ ] **OpenVPN** でリモートアクセス（在宅の社員 ext2 → 社内srv1）
- [ ] NATトラバーサル（NAT配下からIPsecを張る）を確かめる
- [ ] verify.sh に VPN経由の疎通・名前解決を追加
- 削ってよい: NATトラバーサル、証明書認証

## 段階5 監視・性能・QoS・障害訓練（⬜）
- [ ] **NTP**: chrony で全台の時刻を合わせる（ログの時刻をそろえる前提）
- [ ] **syslog集約**: 全台の rsyslog → 監視サーバ mon1 へ転送、`logger` で試す、`logrotate` で回す
- [ ] **SNMP**: snmpd を入れ、`snmpwalk` でIF-MIB（インターフェースの通信量）を取る
- [ ] **Prometheus＋Grafana**（node_exporter・FRRの指標）。NW画面とサーバ画面の2枚
- [ ] **性能**: `iperf3` で帯域を測る、`tc netem` で遅延・損失を入れてTCPの変化を見る
- [ ] **QoS**: `tc htb` で帯域制御・優先制御（例: DNSとSSHを優先）
- [ ] **障害訓練**（検知時間・復旧時間を記録）: ①主系リンク断 ②VRRP Master停止 ③DNS(unbound)停止 ④FWの設定ミス（ルール1行消し）
- [ ] **ポストモーテム**を docs/postmortem/ に1本以上
- [ ] 運用コマンド: `ss`・`sar`・`vmstat`・`iostat`・`top`・`journalctl`・`dmesg`
- 削ってよい: Grafanaの作り込み、SNMP

## 段階6 自動化とCI（⬜）
- [ ] **Ansible**: inventory（YAML）に全機器・IP・BGP・VLANを書く＝設定の正本
- [ ] Jinja2 テンプレートで frr.conf・nftables.conf・ゾーンファイルを生成
- [ ] playbook で投入、`--check --diff` で事前確認、2回流して変更0件（冪等性）
- [ ] **GitHub Actions**: yamllint・shellcheck・設定の文法チェック（`vtysh -C`・`nft -c`・`named-checkconf`・`unbound-checkconf`）
- [ ] 余裕があれば: Actions の中で containerlab を起動して verify.sh まで回す
- [ ] 変更 → PR → CI → 反映 → 戻す（`git revert`）の流れをREADMEに

## 段階7 アカウント・認証・SSH（⬜）
- [ ] 管理用の**踏み台サーバ** bastion を立て、`ssh -J`（ProxyJump）で各サーバへ
- [ ] `sshd_config` を固める: PermitRootLogin no、PasswordAuthentication no、AllowUsers
- [ ] 鍵: `ssh-keygen -t ed25519`・`ssh-agent`・`ssh-add`、ポート転送（`-L`）で社内Webを見る
- [ ] アカウント: `useradd`・`/etc/skel`・`passwd`・`chage`・`sudo`（`/etc/sudoers.d/`）
- [ ] **OpenLDAP** に社員アカウントを集約（LDIF、`ldapadd`・`ldapsearch`）→ 各サーバは **SSSD＋PAM** で認証
- [ ] **fail2ban** でSSHの総当たりを止める（ext1から試す）
- [ ] 挑戦: **802.1X**（FreeRADIUS＋hostapd の有線認証）で、認証したPCだけLANに入れる
- 削ってよい: 802.1X、LDAP（その場合は sudo・鍵認証まで）

## 段階8 社内サービス（⬜）
- [ ] **HTTPS**: `openssl` で社内のルートCA→中間CA→サーバ証明書を作り、nginx をTLS化（古いプロトコルを無効化）
- [ ] **リバースプロキシ・負荷分散**: Webを2台にし、nginx で振り分け・ヘルスチェック・片系停止試験
- [ ] **プロキシ**: Squid で社内からのWebを中継、ACLでサイト制限、**PAC/WPAD** で自動設定
- [ ] **メール**: Postfix（SMTP・submission 587・SMTP認証）＋Dovecot（IMAP）。DNSに **MX・SPF・DKIM・DMARC**、ISP側の **OP25B** を再現
- [ ] **ファイル共有**: Samba（`testparm`・`smbclient`）と NFS（`/etc/exports`・`exportfs`・`showmount`）
- 削ってよい: DKIM・DMARC、Samba

## 段階9 IPv6・ストレージとバックアップ（⬜）
- [ ] **IPv6デュアルスタック**: RA（SLAAC）、DHCPv6、OSPFv3、BGPのIPv6、`ping6`・`traceroute6`
- [ ] FW（nftables `inet`）を IPv6 にも効かせる
- [ ] **バックアップ用ストレージ**: WSL上でループデバイスに **LVM**（pv/vg/lv）→ **XFS**、`/etc/fstab`、`lvextend`＋`xfs_growfs` で拡張、スナップショット
- [ ] 全機器の設定を `rsync`・`tar` で日次バックアップ（**cron**）、リストア手順を試す
- [ ] ラボの起動を **systemd** のユニット（service・timer）にし、`journalctl -u` でログを見る

## +α AlmaLinuxのサーバ（⬜ 余裕があれば）
LinuCのRed Hat系の範囲（yum・rpm・firewalld）を埋めるための追加。時期は決めない。
- [ ] AlmaLinuxのコンテナを1台（例: srv2）足し、`dnf`（`yum`）・`rpm -qa`・`rpm -qi`・`rpm -ql` でパッケージを扱う
- [ ] **firewalld** でホストFW（`firewall-cmd --get-active-zones`・`--add-service`・`--permanent`・`--reload`）。nftablesとの関係（firewalldの裏側はnftables）を確かめる
- [ ] 段階8のApache（httpd）をここに載せ、Debian系のnginxと比べる
- 注意: コンテナにはsystemdがないため、firewalldの起動に工夫が要る（systemd入りのイメージを使うなど）

---

## 対象外にするもの（理由）
| 内容 | 試験範囲 | 理由 |
|---|---|---|
| GRUB・UEFI設定、カーネルのビルド | 1.01.1・2.01.1・2.01.4 | コンテナはホストのカーネルで動くため。教科書と手元のWSLで別に確認する |
| 実ディスクのパーティション作成 | 1.05.2 | ループデバイスで代用（段階9） |
| X Window・デスクトップ | 1.01.5 | ネットワーク検証と関係が薄い |
| 無線LAN（iw・wpa_supplicant） | 2.03.1 | 無線インターフェースがない |
| KVM・virsh | 2.05 | WSL2の入れ子仮想化が必要。余裕があれば最後に |
| テープ（mt・/dev/st*） | 2.04.2 | 機器がない |
