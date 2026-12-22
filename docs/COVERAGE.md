# 試験範囲との対応表

このラボで、**LinuC レベル1・2（Version 10.0）** と **ネットワークスペシャリスト** の範囲のどこを「実際にやったか」をまとめる。
出典: LinuC公式の出題範囲（linuc.org/range/lv1.pdf・lv2.pdf）、IPA ネットワークスペシャリスト試験 シラバス Ver.4.1。

状態: ✅ やった / 🔧 設定あり・確認待ち / ⬜ 予定 / － 対象外（理由は [ROADMAP.md](ROADMAP.md) の末尾）
段階の「2+」はSTP・LACPの追加分、「+α」は余裕があればやる追加分（AlmaLinux）

## LinuC レベル1

### 101試験
| 主題 | 段階 | このラボで使うもの | 状態 |
|---|---|---|---|
| 1.01.1 インストール・起動・停止・SSH接続 | 7 | `ssh`・`~/.ssh/authorized_keys`・`known_hosts` | ⬜ |
| 1.01.2 仮想マシン・コンテナの概念と利用 | 全体 | `docker`（全機器がコンテナ）、containerlab | ✅ |
| 1.01.3 ブートプロセスとsystemd | 9 | `systemctl`（ラボ起動をユニット化） | ⬜ |
| 1.01.4 プロセスの生成・監視・終了 | 3・5 | `ps`・`pgrep`・`kill`（unbound停止の障害訓練）、`&`・`wait`（verify.sh） | 🔧 |
| 1.02.1 所有者とパーミッション | 3 | `chown bind:bind`（BINDのログ・PIDの置き場） | 🔧 |
| 1.02.2 基本的なファイル管理 | 全体・9 | `cp`・`unzip`・`tar`（バックアップ） | 🔧 |
| 1.02.4 ファイルの配置と検索・FHS | 3 | `/etc/bind`・`/var/cache/bind`・`/var/log`・`/run` の使い分け | 🔧 |
| 1.03.1〜1.03.4 コマンドライン・フィルタ・パイプ・正規表現 | 3 | verify.sh の `grep -q`・`awk`・`cut`・`sed`・`head`、`2>&1` | 🔧 |
| 1.04.1〜1.04.2 パッケージ管理（apt・dpkg） | 3 | Dockerfile の `apt-get install`（Debian）、`apk add`（Alpine）、`dpkg -l` | 🔧 |
| 1.04.3〜1.04.4 パッケージ管理（yum・rpm） | +α | AlmaLinuxのサーバで `dnf`（`yum`）・`rpm` | ⬜ |
| 1.05.1 ハードウェア・カーネルモジュール | 2・3 | check-kernel.sh（VLAN・macvlan・nftablesが使えるか） | 🔧 |
| 1.05.2〜1.05.3 パーティション・LVM・ファイルシステム・fstab | 9 | ループデバイスにLVM＋XFS、`mount`・`/etc/fstab` | ⬜ |
| 1.01.5 デスクトップ環境 | － | | － |

### 102試験
| 主題 | 段階 | このラボで使うもの | 状態 |
|---|---|---|---|
| 1.06.1 シェル環境 | 6 | `.bashrc`・`alias`（ラボ操作の短縮） | ⬜ |
| 1.06.2 シェルスクリプト | 3 | verify.sh: 関数・`for`・`case`・`if`・`until`・`$?`・`shift`・`export -f` | 🔧 |
| 1.07.1 IPの基礎（CIDR・プライベート/パブリック・ポート） | 1〜3 | /30・/24・/16の設計、私設⇔公開（NAT）、22/53/80番 | 🔧 |
| 1.07.2 基本的なネットワーク構成 | 1〜3 | `ip addr`・`ip route`・`ip link` | ✅ |
| 1.07.3 ネットワークの問題解決 | 1〜3 | `ping`・`traceroute`・`dig`・`nc`・`ss` | 🔧 |
| 1.07.4 クライアント側のDNS設定 | 3 | `/etc/resolv.conf`（DHCPで配布）、`dig`・`host`・`getent hosts` | 🔧 |
| 1.08.1 アカウント管理 | 7 | `useradd`・`/etc/skel`・`passwd`・`getent passwd` | ⬜ |
| 1.08.2 ジョブスケジューリング | 9 | `cron`（日次バックアップ） | ⬜ |
| 1.09.1 時刻の管理 | 5 | chrony（`chronyc sources`） | ⬜ |
| 1.09.2 システムのログ | 5 | rsyslog の集約、`logger`、`logrotate`、`journalctl` | ⬜ |
| 1.09.3 MTAの基本 | 8 | Postfix、`/etc/aliases`・`newaliases`・`mailq` | ⬜ |
| 1.10.1 セキュリティ管理業務 | 3・7 | `ss -tulpn`・`nmap`・`sudo`・`chage` | 🔧 |
| 1.10.2 ホストのセキュリティ（FW） | 3・+α | nftables（iptablesの後継）で既定拒否のFW、firewalld（+α） | 🔧 |
| 1.10.3 暗号化（SSH鍵・ポート転送・GPG） | 7 | `ssh-keygen -t ed25519`・`ssh-agent`・`ssh -L` | ⬜ |
| 1.10.4 クラウドセキュリティの基礎 | 3・6 | FW・ルーティング・管理NWの分離（考え方の対応づけ） | 🔧 |
| 1.11 オープンソースの文化 | 全体 | FRR・BIND・unbound・nginx などOSSだけで構成、GitHubで公開 | 🔧 |

## LinuC レベル2

### 201試験
| 主題 | 段階 | このラボで使うもの | 状態 |
|---|---|---|---|
| 2.01.1〜2.01.4 GRUB・カーネルのビルド | － | （コンテナでは扱えない） | － |
| 2.01.2 システムの起動のカスタマイズ | 9 | 自作のsystemdユニット、`systemctl enable`・`systemd-delta` | ⬜ |
| 2.01.5 カーネル実行時の管理 | 2・3 | `sysctl`（`ip_forward`・`ignore_routes_with_linkdown`）、`lsmod`・`modinfo`（WSL側で8021q・nf_tables） | 🔧 |
| 2.02 ファイルシステム・LVM | 9 | `pvcreate`・`vgcreate`・`lvcreate`・`lvextend`・`xfs_growfs`・`blkid`・`lsblk` | ⬜ |
| 2.03.1 基本的なネットワーク構成 | 1〜3 | `ip`・`arp`（`ip neigh`） | ✅ |
| 2.03.2 高度なネットワーク構成 | 1〜3・2+ | ルーター機能（IPフォワーディング）、`tcpdump`・`nmap`・`nc`・`ss`、bonding・ブリッジ（2+） | 🔧 |
| 2.03.3 ネットワークの問題解決 | 3・5 | `traceroute`・ログ・verify.sh -v（段階5で `mtr`・`dmesg`） | 🔧 |
| 2.04.1 ソースからのビルド | 6 | `git clone`・`git tag`・`make`（Makefileでラボ操作） | ⬜ |
| 2.04.2 バックアップとリストア | 9 | `rsync`・`tar`、フル/差分/増分 | ⬜ |
| 2.04.4 リソース使用状況 | 5 | `top`・`ps`・`vmstat`・`free`・`iostat`・`sar`・`ss`・`lsof`・`iftop` | ⬜ |
| 2.04.5 監視 | 5 | SNMP、ログ監視、Prometheus＋Grafana（Zabbixの代わりに） | ⬜ |
| 2.04.6 構成管理ツール | 6 | Ansible（inventory・playbook・YAML・冪等性） | ⬜ |
| 2.05 仮想化サーバー（KVM） | － | （WSL2の入れ子仮想化が必要） | － |
| 2.06.1 コンテナの仕組み | 全体・5 | 各機器が別のネットワーク名前空間（コンテナの仕組みそのもの）。`nsenter` で外から覗くのは段階5 | 🔧 |
| 2.06.2 Dockerコンテナとイメージ | 全体 | `docker build`・Dockerfile・`docker exec`・`docker ps`・`docker images` | 🔧 |

### 202試験
| 主題 | 段階 | このラボで使うもの | 状態 |
|---|---|---|---|
| 2.07.1 DHCPサーバー | 2・4・9 | dnsmasq（範囲・ルーター・DNSの配布）、**DHCPリレー**（段階4）、radvd・DHCPv6（段階9） | 🔧 |
| 2.07.2 PAM認証 | 7 | `/etc/pam.d/`・`nsswitch.conf`・SSSD | ⬜ |
| 2.07.3〜2.07.4 LDAPクライアント・OpenLDAPサーバー | 7 | `slapd`・LDIF・`ldapadd`・`ldapsearch` | ⬜ |
| 2.08.1 BINDの設定と管理 | 3 | `named.conf`・`named-checkconf`・`dig`。代替のunboundとdnsmasqも使用 | 🔧 |
| 2.08.2 ゾーン管理 | 3 | ゾーンファイル（SOA・NS・A）、`named-checkzone`、逆引き（PTR） | 🔧 |
| 2.08.3 セキュアなDNS | 3・8 | 非rootで実行（`-u bind`）、再帰の禁止、ゾーン転送の禁止、バージョン秘匿。DNSSEC（`dnssec-keygen`）は段階8 | 🔧 |
| 2.09.2 OpenSSLとHTTPS | 8 | `openssl`（鍵・CSR・自己署名・中間CA） | ⬜ |
| 2.09.3 nginx | 3・8 | 公開Web（段階3）、TLS・リバースプロキシ `proxy_pass`（段階8） | 🔧 |
| 2.09.4 Squid | 8 | `squid.conf`・`acl`・`http_access` | ⬜ |
| 2.09.1 Apache | 8 | nginxとの比較用に1台（任意） | ⬜ |
| 2.10 電子メール（Postfix・Dovecot） | 8 | SMTP・SMTP認証・TLS・IMAP | ⬜ |
| 2.11 ファイル共有（Samba・NFS） | 8 | `testparm`・`smbclient`・`/etc/exports`・`exportfs`・`showmount` | ⬜ |
| 2.12.1 パケットフィルタリング | 3・+α | nftables（既定拒否・ステートフル・NAT・ポート転送＝DNAT）、`/proc/sys/net/ipv4/`、firewalld の `firewall-cmd`（+α） | 🔧 |
| 2.12.2 OpenSSHサーバー | 7 | `sshd_config`（PermitRootLogin・PubkeyAuthentication・AllowUsers・PasswordAuthentication） | ⬜ |
| 2.12.3 OpenVPN | 4 | リモートアクセス（在宅→社内） | ⬜ |
| 2.12.4 セキュリティ業務 | 3・7 | `nmap`・`nc` でポート確認、fail2ban | 🔧 |
| 2.13.1 高可用システム | 1〜3・5 | SPoFの洗い出し、冗長化（BGP 2回線・VRRP）、MTTR（障害訓練で測る） | 🔧 |
| 2.13.2 キャパシティとスケーラビリティ | 5・8 | iperf3で性能測定、Webのスケールアウト＋ロードバランサー | ⬜ |
| 2.13.4 典型的なアーキテクチャ | 3・8 | DMZに公開サーバ・社内に内部サーバ、リバースプロキシ・負荷分散 | 🔧 |

## ネットワークスペシャリスト

### シラバスの工程 → このリポジトリのどこに当たるか
| シラバスの大項目 | このラボでの形 |
|---|---|
| 1 要件定義 | 各段階READMEの冒頭（何を実現するか） |
| 2 設計（論理・物理・アドレス・信頼性・セキュリティ） | READMEの設計表（アドレス・FWポリシー・NAT・DNS） |
| 3 構築とテスト（テスト仕様・実行・評価） | clab.yml＋設定ファイル、`verify.sh`（＝テスト仕様。期待=NGの項目も含む） |
| 4 運用・保守（構成管理・バックアップ） | Git（構成管理）、Ansible（段階6）、バックアップ（段階9） |
| 5 管理（監視・障害の分析と復旧・性能・セキュリティ侵害） | 監視・障害訓練・ポストモーテム（段階5）、FWの破棄カウンタ |
| 6 評価・改善提案 | READMEの「記録」とつまずき、次段階への改善 |

### 午後でよく出るテーマ → 段階
| 分野 | テーマ | 段階 | 状態 |
|---|---|---|---|
| ルーティング | OSPF（エリア・コスト・隣接）、静的経路、既定経路の配布 | 1・3 | ✅ |
| ルーティング | BGP（iBGP/eBGP、LOCAL_PREF、AS_PATHプリペンド、マルチホーム） | 1 | ✅ |
| LAN | VLAN（802.1Q・トランク/アクセス）、L3スイッチ、VLAN間ルーティング | 2 | 🔧 |
| LAN | STP・RSTP（ルートブリッジ・ブロッキング・収束時間）、ループ対策 | 2+ | ⬜ |
| 冗長化 | リンクアグリゲーション（LACP）、ルートブリッジとVRRP Masterの一致 | 2+ | ⬜ |
| 冗長化 | VRRP（仮想IP・仮想MAC・優先度・プリエンプト）、負荷分散のためのMaster分け | 2 | 🔧 |
| 冗長化 | 経路の切替時間、障害検知、SPoF | 1〜3・5 | 🔧 |
| アドレス | DHCP（DORA）、DHCPリレー、IPv6（SLAAC・DHCPv6） | 2・4・9 | 🔧 |
| セキュリティ | FW（ステートフル・既定拒否）、DMZの3セグメント設計 | 3 | 🔧 |
| NAT | NAPT、静的NAT、内部から公開IPに届かない問題（ヘアピン） | 3 | 🔧 |
| DNS | 権威とキャッシュの分離、スプリットDNS、オープンリゾルバ、ゾーン転送 | 3 | 🔧 |
| DNS | DNSSEC、キャッシュポイズニング | 8 | ⬜ |
| VPN | IPsec（IKE・ESP・トンネル）、GRE over IPsec、NATトラバーサル、リモートアクセスVPN | 4 | ⬜ |
| 伝送 | MTU・MSS・フラグメント | 4 | ⬜ |
| 運用 | SNMP、syslog、NTP、監視とアラート | 5 | ⬜ |
| 性能 | 帯域・遅延・損失、TCPのふるまい、QoS（優先制御・帯域制御） | 5 | ⬜ |
| 認証 | 802.1X・RADIUS、LDAP、多要素の考え方 | 7 | ⬜ |
| アプリ層 | HTTP/HTTPS・TLS・証明書チェーン、プロキシ（PAC/WPAD）、リバースプロキシ・負荷分散 | 8 | ⬜ |
| メール | SMTP・submission・OP25B・SPF・DKIM・DMARC | 8 | ⬜ |
| 自動化 | 構成管理・自動化（Ansible）、変更の検証（CI） | 6 | ⬜ |

## まだ入っていない範囲（2026/12/21時点）

段階1〜9と2+を最後までやった場合の見込み: LinuCは主題（小項目）の8割強、ネスペは午後の頻出テーマの大半。ただし現時点で実際に動かして確認できたのは段階1だけ。

| 区分 | 抜けている範囲 | 扱い |
|---|---|---|
| ネスペ | L2の冗長化: STP/RSTP、リンクアグリゲーション（LACP） | **段階2+として組み込み済み** |
| LinuC-1 | yum・rpm（1.04.3〜1.04.4）、firewalld | **+α**（AlmaLinuxのサーバ、余裕があれば） |
| ネスペ | マルチキャスト（IGMP・PIM） | 任意（FRRのpimd） |
| ネスペ | オーバーレイ・SDN系: VXLAN、BGP EVPN | 任意（FRRとcontainerlabのvxlanリンク） |
| ネスペ | 無線LAN、VoIP/SIP、ストレージNW | 対象外（機器・規模の都合）。過去問で補う |
| LinuC-1 | vi（1.03.5）、ハードリンク・シンボリックリンク（1.02.3）、ローカライゼーション（1.08.3） | 作業の中で使い、READMEのコマンド一覧に書く |
| LinuC-2 | ユーザーへの通知（2.04.3: motd・wall） | 段階5の障害訓練で使う |
| LinuC-2 | クラウド上の構成（2.13.3: セキュリティグループ・Floating IP） | AWS（SAA勉強）側で補う |
| LinuC-2 | GRUB・カーネルのビルド・KVM | 対象外（コンテナでは扱えない） |

注意: ネスペ午後は「事例を読んで記述で答える」試験なので、ラボは技術の理解を深めるもの。記述の練習は過去問で別にやる。
