# Run with Intel macOS Ruby 4.0.10 under Perry. All traffic stays on loopback.
require "socket"
require "csv"
require "json"
require "yaml"
require "zlib"
require "tmpdir"

puts RUBY_DESCRIPTION
rows = CSV.parse("id,name\n1,Café\n2,東京\n", headers: true).map(&:to_h)
raise "CSV decode failed" unless rows.map { |row| row["name"] } == ["Café", "東京"]
Dir.mktmpdir do |dir|
  path = File.join(dir, "rows.yaml")
  File.write(path, YAML.dump(rows))
  raise "YAML round trip failed" unless YAML.safe_load_file(path) == rows
end
puts "PASS UTF-8 CSV and YAML file round trip"

payload = Zlib.deflate(JSON.generate(rows))
Socket.pair(:UNIX, :STREAM, 0) do |sender, receiver|
  sender.write(payload)
  sender.close_write
  raise "binary payload changed" unless receiver.read == payload
end
puts "PASS binary data over a Unix socket pair"

TCPServer.open("127.0.0.1", 0) do |server|
  worker = Thread.new do
    peer = server.accept
    begin
      records = JSON.parse(Zlib.inflate(peer.read))
      peer.write(JSON.generate(records.reverse))
    ensure
      peer.close
    end
  end
  TCPSocket.open("127.0.0.1", server.addr[1]) do |client|
    client.write(payload)
    client.close_write
    raise "unexpected TCP reply" unless JSON.parse(client.read) == rows.reverse
  end
  worker.value
end
puts "PASS threaded TCP request and reply with compressed JSON"
