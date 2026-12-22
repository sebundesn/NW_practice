# 架空の会社ネットワーク検証ラボ（containerlab + FRR）

ネットワークスペシャリスト試験で学んだ企業ネットワークを、架空の会社「corp.example」として**実際に組み、障害と負荷を試す**ラボです。
ルーター・スイッチ・サーバはすべてLinuxコンテナとOSS（FRR・nftables・BIND・unbound・nginx など）で作り、
LinuC レベル1・2 の範囲のコマンドと設定を、できるだけ多く実際の構築・運用の中で使っています。

- やることリストと日程: [docs/ROADMAP.md](docs/ROADMAP.md)
- 試験範囲（LinuC・ネスペ）との対応表: [docs/COVERAGE.md](docs/COVERAGE.md)

## 完成形のイメージ
```
 HQ                                                        ISP
  pc1,pc2 -- sw1 -- cs1/cs2 -- r1 --+-- r2 ===(primary)=== r4 -- ext1 (internet)
  srv1            (VRRP)   (FW/NAT) +-- r3 ---(backup)---- r4
                               |                           |
                          DMZ: dmz1 (Web, DNS)             |
 Branch                                                    |
  pc3 -- r5 ================ IPsec VPN (stage 4) ==========+
```
- 本社（HQ）: VLANで社員と開発を分け、L3スイッチ2台をVRRPで冗長化。srv1がDHCPと社内向けDNS
- 境界: r1がFW・NAT。公開サーバはDMZ（dmz1）に置く
- 社外: ISP（r4）へ2回線（BGPで主系 primary・副系 backup）
- 支社（Branch）: 段階4でIPsec VPNにより本社とつなぐ

## 段階と進み具合
| 段階 | 内容 | 状態 |
|---|---|---|
| 1 | OSPF・BGPで2回線の冗長化（[stage1-ospf](stage1-ospf/README.md) / [stage1-bgp](stage1-bgp/README.md)） | ✅ |
| 2 | 本社LAN: VLAN・VRRP・DHCP（[stage2-hq](stage2-hq/README.md)） | 🔧 確認中 |
| 2+ | L2の冗長化: STP・RSTP・LACP（stage2-hqに追加） | ⬜ |
| 3 | FW・NAT・DMZ・DNS・Web（[stage3-dmz](stage3-dmz/README.md)） | 🔧 確認中 |
| 4 | 支社と拠点間VPN（IPsec・GRE）、リモートアクセス、DHCPリレー | ⬜ |
| 5 | 監視・性能・QoS・障害訓練・ポストモーテム | ⬜ |
| 6 | Ansibleで全台の設定を自動化、GitHub ActionsでCI | ⬜ |
| 7 | アカウント・SSH踏み台・LDAP・802.1X | ⬜ |
| 8 | HTTPS・負荷分散・プロキシ・メール・ファイル共有 | ⬜ |
| 9 | IPv6デュアルスタック、LVMとバックアップ、systemd | ⬜ |
| +α | AlmaLinuxのサーバ（yum・rpm・firewalld）。余裕があれば | ⬜ |

## このラボで説明できること
- **経路の冗長化**: BGPで2回線（行きはLOCAL_PREF、帰りはAS_PATHプリペンド）、社内はOSPF、ゲートウェイはVRRP。回線を切って切り替わりを確かめる
- **境界の守り方**: 社内・DMZ・社外の3つに分け、ステートフルFWで既定拒否。社内からはNAPT、公開サーバは静的NAT
- **DNSの設計**: 社外向けの権威DNS（BIND）と社内向けのキャッシュDNS（unbound）を分け、同じ名前に社内・社外で違う住所を返す（スプリットDNS）
- **テストの自動化**: `verify.sh` が「つながるべき通信」と「止まるべき通信」の両方を確かめ、OK/NGを一覧にする

## 使っている技術
| 分野 | 技術 |
|---|---|
| ルーティング | FRR（OSPF・BGP・VRRP） |
| L2 | Linuxブリッジ（VLAN対応）、802.1Qサブインターフェース、macvlan |
| セキュリティ | nftables（FW・NAPT・静的NAT）、conntrack |
| サーバ | BIND、unbound、dnsmasq（DHCP）、nginx |
| 基盤 | Docker、containerlab、WSL2（Ubuntu） |
| 確認 | bash（verify.sh）、dig、curl、nc、nmap、tcpdump |

## 動かし方
前提: Windows＋WSL2（Ubuntu）、Docker、containerlab。メモリは8GB以上を推奨。
```bash
git clone https://github.com/sebundesn/NW_practice.git
cd NW_practice
docker build -t lab-linux  images/lab-linux
docker build -t lab-server images/lab-server
docker build -t lab-frr    images/lab-frr
cd stage3-dmz
sh check-kernel.sh                 # カーネル機能の確認（OKが5行）
clab deploy -t corp.clab.yml       # 起動
./verify.sh                        # 確認（OK/NGの一覧）
clab destroy -t corp.clab.yml --cleanup
```

## 作業と記録の進め方
1. 作業はこのリポジトリ（`~/NW_practice`）の中だけで行う。別のフォルダにコピーしない
2. 確認の出力は `results/` に保存する（例: `./verify.sh | tee ../results/stage3-verify-$(date +%Y%m%d).txt`）
3. 各段階のREADMEの「記録」に、結果・つまずき・直し方を書く
4. コミットしてGitHubへ: `git add . && git commit -m "段階3: verify結果" && git push`
5. 段階が終わったら目印を付ける: `git tag stage3 && git push --tags`（あとからその時点の状態に戻せる）
6. 新しい段階の設定を受け取る前に、自分の変更は必ずコミットしておく

## ディレクトリ
```
images/        コンテナイメージ（lab-linux: PC・スイッチ、lab-server: DNS・Web、lab-frr: FRR＋nftables）
stage1-ospf/   段階1-1 OSPF
stage1-bgp/    段階1-2 BGP
stage2-hq/     段階2 本社LAN
stage3-dmz/    段階3 FW・NAT・DMZ・DNS・Web
results/       確認の出力（verify.sh の結果など）
docs/          ロードマップ、試験範囲との対応表
```

## 設計で考えたこと
- **なぜcontainerlab＋FRRか**: 無料で、PC1台に十数台の機器を立てられる。構成をYAMLで書けるので、Gitで管理でき、作り直しも一瞬
- **r1をルーター兼FWにした理由**: 小〜中規模の企業ではUTM（FW一体型ルーター）が境界を担う構成が多いため。経路制御はFRR、FW・NATはnftablesと役割を分けている
- **社内の既定経路はr1が配る**: 社外・DMZへの通信を必ずFWに通すため（OSPFの `default-information originate`）
- **私設アドレスはISPへ広報しない**: 段階2では192.168.0.0/16を広報していたが、段階3でNATを入れ、公開アドレス198.51.100.0/24だけを広報するように変更

## 記録・つまずき
| 日付 | 段階 | 内容 |
|---|---|---|
| 〜12/20 | 1 | OSPF・BGPのラボを構築。主系/副系の切り替えを確認 |
| 12/21 | 2 | 設定を見直して、OSPFだけを話す機器（cs1/cs2）が管理用eth0の既定経路を使い、社外宛てが管理NWへ流れる問題に気づいた。r1からOSPFで既定経路を配り、管理用の既定経路を消して修正 |
| | 3 | （verify.sh の結果を記入） |
