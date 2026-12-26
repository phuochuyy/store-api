require 'rails_helper'
require 'open3'
require 'socket'
require 'opentelemetry/exporter/otlp'

RSpec.describe Traces do
  it 'records nothing without a place to send it' do
    expect(described_class).not_to be_enabled
    expect(described_class.current_id).to be_nil
    expect { described_class.annotate('request_id' => 'abc') }.not_to raise_error
  end

  # OpenTelemetry patches libraries and cannot undo it, so it runs in a process of its own. That one
  # is a complete Rails, which sends real OTLP to the server below.
  describe 'with a collector' do
    before(:all) { @spans, @output = run_traced_app }

    let(:spans) { @spans }
    let(:requests) { spans.select { |span| span.kind == :SPAN_KIND_SERVER } }
    let(:listing) { requests.find { |span| attributes(span)['request_id'] == 'listing' } }
    let(:failure) { requests.find { |span| attributes(span)['request_id'] == 'failure' } }

    it 'finds a request by its id, with its queries in the same trace' do
      expect(listing.name).to eq('GET /api/v1/products')
      expect(attributes(listing)).to include('http.response.status_code' => 200)

      same_trace = spans.select { |span| span.trace_id == listing.trace_id }
      expect(same_trace.map { |span| attributes(span)['db.statement'] }).to include(match(/FROM "products"/))
    end

    it 'shows the exception behind a 500, although the controller rescues it' do
      event = failure.events.find { |e| e.name == 'exception' }

      expect(failure.status.code).to eq(:STATUS_CODE_ERROR)
      expect(attributes(event)['exception.message']).to eq('no mailbox [email]')
    end

    it 'hides personal data' do
      expect(attributes(listing)['url.query']).to eq('search=pro&email=[FILTERED]')
      expect(spans.map(&:to_json).join).not_to include('jane')
    end

    it 'leaves out health checks' do
      expect(requests.size).to eq(2)
    end

    it 'gives the log lines the id of the trace' do
      expect(@output).to include("trace of listing: #{listing.trace_id.unpack1('H*')}")
    end
  end

  def attributes(record)
    record.attributes.to_h { |pair| [pair.key, pair.value.public_send(pair.value.value)] }
  end

  def script
    <<~RUBY
      log = StringIO.new
      Rails.logger.broadcast_to(Logs.json_logger(log))
      app = ActionDispatch::Integration::Session.new(Rails.application)
      app.get '/api/v1/health'
      app.get '/api/v1/products?search=pro&email=jane@example.com', headers: { 'X-Request-ID' => 'listing' }
      Products::ProductService.define_singleton_method(:list_products) { |**| raise 'no mailbox jane@example.com' }
      app.get '/api/v1/products', headers: { 'X-Request-ID' => 'failure' }
      line = log.string.lines.map { |l| JSON.parse(l) }.find { |l| l['request_id'] == 'listing' && l['status'] }
      puts "trace of listing: \#{line['trace_id']}"
    RUBY
  end

  def run_traced_app
    server = TCPServer.new('127.0.0.1', 0)
    bodies = Queue.new
    collector = Thread.new { loop { receive(server.accept, bodies) } }
    output = run_script('OTEL_EXPORTER_OTLP_ENDPOINT' => "http://127.0.0.1:#{server.addr[1]}",
                        'OTEL_EXPORTER_OTLP_COMPRESSION' => 'none')

    [Array.new(bodies.size) { spans_in(bodies.pop) }.flatten, output]
  ensure
    collector&.kill
    server&.close
  end

  def run_script(environment)
    output, status = Open3.capture2e(environment, 'bin/rails', 'runner', script)
    raise output unless status.success?

    output
  end

  def receive(client, bodies)
    headers = client.gets("\r\n\r\n")
    bodies << client.read(headers[/^content-length: (\d+)/i, 1].to_i)
    client.write("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
  ensure
    client.close
  end

  def spans_in(body)
    request = Opentelemetry::Proto::Collector::Trace::V1::ExportTraceServiceRequest.decode(body)
    request.resource_spans.flat_map { |resource| resource.scope_spans.flat_map { |scope| scope.spans.to_a } }
  end
end
