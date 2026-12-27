require "socket"

# One-shot HTTP server for tests: serves the queued responses in order and
# records each request (method, path, headers, body).
class LocalHttpServer
  Request = Struct.new(:method, :path, :headers, :body, keyword_init: true)

  attr_reader :port, :requests

  def initialize(responses)
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @requests = []
    @thread = Thread.new do
      responses.each { |status, body| handle(status, body) }
    rescue IOError, Errno::ECONNRESET
      nil
    end
  end

  def url(path = "/")
    "http://127.0.0.1:#{port}#{path}"
  end

  def finish
    @thread.join(5)
    @server.close unless @server.closed?
  end

  private
    def handle(status, body)
      socket = @server.accept
      request_line = socket.gets.to_s
      headers = {}
      while (line = socket.gets) && line != "\r\n"
        name, value = line.split(": ", 2)
        headers[name.downcase.strip] = value.to_s.strip
      end
      length = headers["content-length"].to_i
      request_body = length.positive? ? socket.read(length).to_s : ""
      method, path = request_line.split
      @requests << Request.new(method: method, path: path, headers: headers, body: request_body)
      body = body.call(@requests.last) if body.respond_to?(:call)

      response_body = body.is_a?(String) ? body : JSON.generate(body)
      socket.write "HTTP/1.1 #{status} X\r\nContent-Type: application/json\r\nContent-Length: #{response_body.bytesize}\r\nConnection: close\r\n\r\n#{response_body}"
      socket.close
    end
end
