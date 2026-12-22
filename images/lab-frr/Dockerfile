# r1（境界ルーター兼ファイアウォール）用: FRR に nftables などを足したイメージ（段階3以降）
#   docker build -t lab-frr ~/NW_practice/images/lab-frr
#   nftables        … FW・NAT
#   conntrack-tools … NATの変換表を見る（conntrack -L）
#   tcpdump         … NAT前後のパケットを見る
ARG FRR_IMAGE=quay.io/frrouting/frr:containerlab-10.7.1
FROM ${FRR_IMAGE}
# FRRの公式イメージはAlpine。念のためDebian系でも入るようにしておく
RUN if command -v apk >/dev/null 2>&1; then \
      apk add --no-cache nftables conntrack-tools tcpdump; \
    else \
      apt-get update && apt-get install -y --no-install-recommends nftables conntrack tcpdump \
      && rm -rf /var/lib/apt/lists/*; \
    fi
