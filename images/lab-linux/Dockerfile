# PC・サーバ・L2スイッチ役の共通イメージ（段階3以降も使い回す）
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      iproute2 iputils-ping traceroute tcpdump dnsmasq-base isc-dhcp-client \
      curl dnsutils iperf3 procps \
 && rm -rf /var/lib/apt/lists/*
CMD ["sleep", "infinity"]
