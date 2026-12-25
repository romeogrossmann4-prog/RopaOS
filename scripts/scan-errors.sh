for f in /mnt/c/Users/germa/.config/freebuff-desktop/local-projects/e84484f5-a6f3-46c0-8b41-a66316dbeac6/build/rootfs-logs/*.log; do
  if grep -qi 'ERROR' "$f"; then
    echo "=== $(basename "$f")"
    grep -i 'ERROR' "$f" | tail -1
  fi
done