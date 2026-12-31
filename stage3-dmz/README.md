# 段階3: FW・NAT・DMZ・DNS・Web（stage3-dmz）

段階2の本社LANに、**境界のファイアウォール**と**公開サーバ用のDMZ**を足します。
ネスペ午後でよく出る「DMZ・NAT・DNSの内部/外部の分離」を、実際に動かして確かめる段階です。

## 構成図
```
              ext1 (203.0.113.10)
               |
              r4   ISP AS65002
             /  \
           r2 -- r3            AS65001 (primary / backup)
             \  /
              r1 --eth5-- dmz1 (192.168.100.10: BIND, nginx)
        eth3 /  \ eth4         r1 = router + FW/NAT (nftables)
           cs1  cs2            VRRP
             \  /
             sw1               VLAN10 / VLAN20
            / |  \
         pc1 pc2 srv1          srv1 = DHCP (dnsmasq) + DNS (unbound)
```
- ext1: インターネット上の利用者　- r4: ISP　- r2/r3: 主系・副系の回線（段階1）
- r1: 境界ルーター兼ファイアウォール。DMZ（eth5）に公開サーバ dmz1 をつなぐ
- dmz1: 社外向けDNS（BIND）と公開Web（nginx）　- srv1: DHCPと社内向けDNS（unbound）

## 設計

### アドレス
| 区分 | アドレス | 備考 |
|---|---|---|
| 会社の公開アドレス | 198.51.100.0/24 | r1がBGPでISPへ広報（段階2の192.168.0.0/16はもう出さない） |
| NAPT用 | 198.51.100.1 | r1のループバック。社内からの通信はすべてこのアドレスになる |
| 公開サーバ | 198.51.100.10 ⇔ 192.168.100.10 | 静的NAT（DNAT） |
| DMZ | 192.168.100.0/24 | r1 eth5 = .1、dmz1 = .10 |
| インターネット側 | 203.0.113.0/24 | r4 eth3 = .1、ext1 = .10 |

### ファイアウォール（r1 の nftables、既定は拒否）
| # | 送信元 | 宛先 | サービス | 動作 | 理由 |
|---|---|---|---|---|---|
| 1 | 社内 | 社外・DMZ・社内 | すべて | 許可 | 社員の通常業務 |
| 2 | 社外 | dmz1 | TCP 80、TCP/UDP 53 | 許可 | 公開Webと社外向けDNSだけ |
| 3 | DMZ | 社内 | すべて | 拒否（数を記録） | 公開サーバが乗っ取られても社内へ入らせない |
| 4 | 上記以外（社外→社内、DMZ→社外など） | | | 拒否（数を記録） | 既定拒否 |
| – | 戻りの通信 | | | 許可 | ステートフル（`ct state established`） |

r1自身あて（input）は、管理NW・ICMP・OSPF・iBGP（ループバック同士のTCP 179）だけを許可。

### NAT
| 種類 | 変換 | 使う場面 |
|---|---|---|
| NAPT（SNAT） | 192.168.0.0/16 → 198.51.100.1 | 社内から社外へ |
| 静的NAT（DNAT） | 198.51.100.10:80,53 → 192.168.100.10 | 社外から公開サーバへ |

### DNS（権威とキャッシュを分ける＋スプリットDNS）
| サーバ | ソフト | 役割 | www.corp.example の答え | 社内の名前(srv1) |
|---|---|---|---|---|
| dmz1 | BIND | 社外向けの**権威**DNS。再帰しない・ゾーン転送しない | 198.51.100.10 | 載せない |
| srv1 | unbound | 社内向けの**キャッシュ**DNS。社内の端末だけに答える | 192.168.100.10 | 192.168.10.10 |

社内から公開アドレス198.51.100.10には届かない（DNATは社外側だけ）ので、
社内のDNSは私設アドレスを返す必要がある ― これが**スプリットDNS**を使う理由（確認4-4）。

## 動かし方（Ubuntu / WSL2、リポジトリ NW_practice の中で）
```bash
cd ~/NW_practice
docker build -t lab-linux  images/lab-linux
docker build -t lab-server images/lab-server
docker build -t lab-frr    images/lab-frr
sh stage3-dmz/check-kernel.sh                               # OKが5行出ればよい
(cd stage2-hq && clab destroy -t hq.clab.yml --cleanup)     # 段階2を動かしていたら止める
cd stage3-dmz && clab deploy -t corp.clab.yml
./verify.sh | tee ../results/stage3-verify-$(date +%Y%m%d).txt              # 全部OKならこの段階は完成
./verify.sh --failover | tee ../results/stage3-failover-$(date +%Y%m%d).txt # 切り替え試験（任意）
```
- `verify.sh` でNGが出たら `./verify.sh -v` で、失敗したコマンドと出力が出ます
- VRRPが `Initialize` のままなら `sh fix-vrrp.sh`
- ラボを作り直した直後は、pc1・pc2 にまだアドレスが無い。手でコマンドを試す前に `docker exec clab-corp-pc1 dhclient -v eth1`（pc2 も同じ）。`./verify.sh` を先に1回流しても同じ（最初にDHCPを取り直す）

## 手で見ておくもの（面接で「何を見て確かめたか」を話せるように）
| 見たいもの | コマンド |
|---|---|
| FWのルールと破棄した数 | `docker exec clab-corp-r1 nft list ruleset` |
| NATの変換表 | `docker exec clab-corp-pc1 curl -sS http://203.0.113.10/ && docker exec clab-corp-r1 conntrack -L -p tcp --dport 80`（行は約2分で消えるので続けて実行。`-sS` はエラーだけは表示する） |
| NAT後の送信元 | `docker exec clab-corp-r1 tcpdump -ni eth1 -c 4 tcp port 80`（別の端末でpc1から `curl -sS http://203.0.113.10/`） |
| 待ち受けポート | `docker exec clab-corp-dmz1 ss -tulpn`（同じ行がCPUの数だけ並ぶ。まとめるなら `ss -tulnH \| awk '{print $1, $5}' \| sort -u`） |
| DNSの答えの違い | `docker exec clab-corp-pc1 dig www.corp.example` と `docker exec clab-corp-ext1 dig www.corp.example @198.51.100.10` |
| 再帰しないこと | `docker exec clab-corp-ext1 dig example.com @198.51.100.10`（status: REFUSED） |
| 設定の検査 | `docker exec clab-corp-dmz1 named-checkconf` ／ `named-checkzone corp.example /etc/bind/db.corp.example` ／ `docker exec clab-corp-srv1 unbound-checkconf` |
| ポートスキャン | `docker exec clab-corp-ext1 nmap -Pn -p 22,53,80,443 198.51.100.10`（80・53だけopen） |
| DNSの問い合わせログ | `docker exec clab-corp-dmz1 tail /var/log/named/query.log` ／ `docker exec clab-corp-srv1 tail /var/lib/unbound/unbound.log` |
| Webのアクセスログ | `docker exec clab-corp-dmz1 tail /var/log/nginx/access.log`（社外からの送信元が203.0.113.10のまま＝DNATは送信元を変えない） |

## 発展（余裕があれば）

### A. 公開DNSの待ち受けを絞る（ss で見つけて、設定で直す）
`ss -tulpn` で見ると、dmz1 の named は**管理用ネットワーク（172.20.20.x）でも**53番で待ち受けている。
named.conf が `listen-on { any; };`（持っているアドレス全部）だから。公開DNSが、関係ないネットワークにまで口を開けている。

**1. 今の状態を見る**
```bash
cd ~/NW_practice/stage3-dmz
docker exec clab-corp-dmz1 ss -tulnH 'sport = :53' | awk '{print $1, $5}' | sort -u
```
**期待**: TCP・UDP それぞれで `127.0.0.1:53`・`172.20.20.x:53`・`192.168.100.10:53`

**2. 管理用ネットワークから本当に答えてしまうか確かめる**
```bash
MGMT=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' clab-corp-dmz1)
echo $MGMT
docker run --rm --network clab lab-linux dig +short @$MGMT www.corp.example
```
**期待**: `198.51.100.10` が返る ＝ FW（r1）を通らない管理用の道から、公開DNSに問い合わせできてしまう
（`clab` は containerlab の管理用ネットワークの名前。`docker network ls` で見られる）

**3. 設定を直し、反映の前に検査する**
```bash
sed -i 's/listen-on { any; };/listen-on { 192.168.100.10; 127.0.0.1; };/' dmz1/named.conf
grep -n 'listen-on ' dmz1/named.conf
docker run --rm -v "$PWD/dmz1/named.conf:/etc/bind/named.conf:ro" lab-server named-checkconf /etc/bind/named.conf
```
**期待**: grep で `listen-on { 192.168.100.10; 127.0.0.1; };`、named-checkconf は何も表示しない（＝文法OK）

**4. ラボを作り直して反映する**
```bash
clab destroy -t corp.clab.yml --cleanup
clab deploy -t corp.clab.yml
```
named.conf は `binds` でファイル1つだけをコンテナに見せている。`sed -i` はファイルを作り直すので、動いているコンテナは古いファイルを見たままになる。だから作り直す。

**5. 直ったか確かめる**
```bash
docker exec clab-corp-dmz1 ss -tulnH 'sport = :53' | awk '{print $1, $5}' | sort -u
MGMT=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' clab-corp-dmz1)
docker run --rm --network clab lab-linux dig +short +tries=1 +time=2 @$MGMT www.corp.example
./verify.sh
```
**期待**:
- ss から `172.20.20.x:53` が消える
- 管理用からの dig は答えが返らない（`connection refused` など）
- verify.sh は今までどおり全部OK（社外からは 198.51.100.10 → DNAT → 192.168.100.10 で届くので影響なし）

**6. 記録する**
```bash
git add dmz1/named.conf
git commit -m "段階3: 公開DNSの待ち受けを必要なアドレスだけに絞る"
```

**分かること**:
- 守りは「FWが通す口（外から nmap）」「サーバが開けている口（中から ss）」に加えて、「**どのネットワークで**待ち受けるか」も絞る（多層防御）
- 管理用ネットワークは FW を通らない裏道になりやすい。本番でも、管理用の口と公開用の口は分ける

**挑戦**: nginx も `0.0.0.0:80` で、管理用ネットワークでも待ち受けている。ただし `web/whoami.conf` は ext1 と共用なので、そこにアドレスは書けない。dmz1 用に `listen 192.168.100.10:80 default_server;` の設定ファイルを分けて、`corp.clab.yml` の dmz1 の `binds` を差し替える。

## 記録（動かしたら書く）
| 日付 | やったこと | 結果 | つまずき・分かったこと |
|---|---|---|---|
| | verify.sh | OK __ / NG __ | |
| | verify.sh --failover | 主系断の損失 __ / 75、VRRP切替の損失 __ / 75 | |
| | 発展A（待ち受けを絞る） | 管理用からの dig：直す前 __ ／ 直した後 __ | |

## この段階で使った技術
- ネスペ: DMZ、ステートフルFW、既定拒否、NAPT、静的NAT、権威DNSとキャッシュDNSの分離、スプリットDNS、オープンリゾルバ対策、ゾーン転送の制限、OSPFでの既定経路配布
- LinuC: nftables（iptablesの後継）、BIND（named.conf・ゾーンファイル・named-checkconf・named-checkzone）、unbound、nginx、dig、ss、nc、nmap、tcpdump、curl、Dockerfile・docker build
