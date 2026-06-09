#!/bin/bash
PORT=9000
FOLDER=""
MODE="default"
ORDER_SCRIPT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -s) MODE="sort"; shift ;;
    -t) MODE="time"; shift ;;
    -help|--help)
      echo "Usage: ./slideshow.sh [-s|-t] <folder> [order.sh]"
      echo ""
      echo "  <folder>    画像フォルダ (jpg/jpeg/png/heic)"
      echo "  -s          名前順"
      echo "  -t          更新日時順"
      echo "  order.sh    表示順を制御するスクリプト（ファイルパスを1行ずつ出力）"
      echo ""
      echo "  デフォルト: diropen順（sort無し）"
      exit 0
      ;;
    -*)
      echo "Unknown option: $1"
      echo "Try: ./slideshow.sh -help"
      exit 1
      ;;
    *)
      if [ -z "$FOLDER" ]; then
        FOLDER="$1"
      else
        ORDER_SCRIPT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
      fi
      shift ;;
  esac
done

if [ -z "$FOLDER" ]; then
  echo "Usage: ./slideshow.sh [-s] <folder> [order.sh]"
  exit 1
fi

if [ ! -d "$FOLDER" ]; then
  echo "Error: Folder not found: $FOLDER"
  exit 1
fi

[ -n "$ORDER_SCRIPT" ] && MODE="custom"

# ポート確認 → kill
while lsof -Pi :$PORT -sTCP:LISTEN -t >/dev/null 2>&1; do
  echo "Killing process on port $PORT"
  lsof -Pi :$PORT -sTCP:LISTEN -t | xargs kill -9 2>/dev/null
  sleep 1
done

# Ruby サーバースクリプト生成
cat > "$FOLDER/server.rb" << 'RUBYEOF'
require 'webrick'

port        = ARGV[0].to_i
mode        = ARGV[1]
order_script = ARGV[2] || ""

server = WEBrick::HTTPServer.new(
  :Port => port,
  :AccessLog => [],
  :Logger => WEBrick::Log.new("/dev/null"),
  :RequestTimeout => 300
)

trap("INT") { server.shutdown }

$i = 0

def get_files(mode, order_script)
  case mode
  when "sort"
    Dir.glob("*.{jpg,jpeg,png,heic,JPG,JPEG,PNG,HEIC}").sort
  when "time"
    Dir.glob("*.{jpg,jpeg,png,heic,JPG,JPEG,PNG,HEIC}").sort_by { |f| File.mtime(f) }
  when "custom"
    `#{order_script}`.split("\n").map { |f| File.basename(f.strip) }.reject(&:empty?)
  else
    Dir.glob("*.{jpg,jpeg,png,heic,JPG,JPEG,PNG,HEIC}")
  end
end

server.mount_proc '/' do |req, res|
  if req.path == '/next'
    files = get_files(mode, order_script)
    if files.length > 0
      $i = $i % files.length
      filename = files[$i]
      $i = ($i + 1) % files.length
      res.status = 302
      res['Location'] = '/image/' + filename
    else
      res.status = 404
      res.body = 'No images found'
    end
  elsif req.path.start_with?('/image/')
    filename = File.basename(req.path)
    filepath = File.join(Dir.pwd, filename)
    if File.exist?(filepath)
      ext = File.extname(filename).downcase
      res['Content-Type'] = case ext
        when '.png'  then 'image/png'
        when '.heic' then 'image/heic'
        else 'image/jpeg'
      end
      res['Content-Length'] = File.size(filepath).to_s
      res.body = File.read(filepath, encoding: 'binary')
    else
      res.status = 404
    end
  else
    res['Content-Type'] = 'text/html'
    res.body = <<HTML
<!DOCTYPE html>
<html>
<body style="margin:0; background:black;">
<img id="img" style="width:100%; height:100vh; object-fit:contain;" />
<script>
function next() {
  document.getElementById('img').src = '/next?t=' + Date.now();
  setTimeout(next, 3000);
}
next();
</script>
</body>
</html>
HTML
  end
end

server.start
RUBYEOF

# Ruby サーバー起動
cd "$FOLDER"
ruby server.rb $PORT "$MODE" "$ORDER_SCRIPT" &
RUBY_PID=$!

sleep 2

# Chrome kiosk モード起動（既存プロセスをkillしてから起動）
pkill -x "Google Chrome" 2>/dev/null
sleep 1
/Applications/Google\ Chrome.app/Contents/MacOS/Google\ Chrome --kiosk "http://localhost:$PORT/" &

echo "Server running on http://localhost:$PORT/ (PID: $RUBY_PID)"
echo "Press Ctrl+C to stop"

wait $RUBY_PID
