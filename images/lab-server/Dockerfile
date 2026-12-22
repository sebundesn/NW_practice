# サーバ役（DNS・Web）と社外の利用者役の共通イメージ（段階3以降）
#   先に lab-linux を作ってから: docker build -t lab-server ~/NW_practice/images/lab-server
FROM lab-linux
RUN apt-get update && apt-get install -y --no-install-recommends \
      bind9 bind9-utils unbound nginx nmap netcat-openbsd \
 && rm -rf /var/lib/apt/lists/* \
 && rm -f /etc/nginx/sites-enabled/default
CMD ["sleep", "infinity"]
