#!/bin/zsh
# Lets keeper.c run a made-up app next to a made-up nfcd: however the app ends, nfcd must not stay stopped and no job may be left.
set -eu
work=$(mktemp -d /tmp/inlay-keeper.XXXXXX) name=fake-nfcd-$$
trap 'pkill -9 $name || true; rm -rf "$work"' EXIT
clang -Wall -Wextra -Werror -DNFCD="\"$name\"" Sources/Radio/keeper.c -o "$work/keeper"
print 'int pause(void); int main(void) { pause(); }' | clang -x c - -o "$work/$name"
for ending in 'exit 0' 'kill -9 $$'; do
  "$work/$name" & disown
  print "#!/bin/sh\n[ -e $work/ran ] || $work/$name & \nsleep 0.5; ps -o stat= -p \$(pgrep $name) > $work/ran; [ '$ending' = 'exit 0' ] && rm $work/job; $ending" > "$work/Inlay"
  chmod +x "$work/Inlay"; touch "$work/job"; rm -f "$work/ran"
  "$work/keeper" "$work/job" test.inlay 2>/dev/null
  [[ $(<"$work/ran") == T* ]] || { print "✗ nfcd was not stopped ($ending)"; exit 1 }
  [[ ! -e "$work/job" ]] && ! pgrep -q $name || { print "✗ something was left behind ($ending)"; exit 1 }
done
print "✓ keeper"
