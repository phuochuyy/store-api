require 'rails_helper'
require 'sidekiq/job_logger'

RSpec.describe Logs do
  let(:output) { StringIO.new }
  let(:logger) { described_class.json_logger(output) }
  let(:lines) { output.string.lines.map { |line| JSON.parse(line) } }

  describe 'a line' do
    it 'is one JSON object with the time, the level and the message' do
      logger.warn("first\nsecond")

      expect(lines).to contain_exactly(
        include('level' => 'warn', 'source' => 'rails', 'message' => "first\nsecond", 'time' => match(/T.*Z\z/))
      )
    end

    it 'turns the keys of a hash into fields' do
      logger.info(path: '/api/v1/products', status: 200)

      expect(lines.first).to include('path' => '/api/v1/products', 'status' => 200)
      expect(lines.first).not_to have_key('message')
    end

    it 'tells the class and the place of an exception' do
      logger.error(begin
        raise ArgumentError, 'wrong'
      rescue ArgumentError => e
        e
      end)

      expect(lines.first['message']).to include('ArgumentError', 'wrong', 'logs_spec.rb')
    end

    it 'hides email addresses, also in URLs' do
      logger.info('550 no mailbox <jane.doe+shop@mail.example.com>')
      logger.info(path: '/users/jane%40example.com')

      expect(lines.pluck('message', 'path').flatten.compact)
        .to eq(['550 no mailbox <[email]>', '/users/[email]'])
    end

    it 'survives bytes that are not UTF-8' do
      logger.info("caf\xE9".b)

      expect(lines.first['message']).to eq('caf�')
    end
  end

  describe 'the request id' do
    # What Sidekiq does around a job, and before it queues one.
    def running(job, &)
      Sidekiq::JobLogger.new(Sidekiq.default_configuration).prepare(job, &)
    end

    def enqueue
      job = { 'class' => 'LoggedJob', 'jid' => '1' }
      Sidekiq.default_configuration.client_middleware.invoke('LoggedJob', job, 'default', nil) { job }
    end

    it 'is on the lines written while a request runs' do
      app = Logs::RequestMiddleware.new(->(_env) { logger.info('inside') })
      app.call('action_dispatch.request_id' => 'abc')

      expect(lines.first['request_id']).to eq('abc')
    end

    it 'follows a request into its jobs, and into the jobs of those jobs' do
      Logs::Context.request_id = 'abc'
      job = enqueue
      Logs::Context.reset

      running(job) { logger.info('in the job') }
      expect(lines.first).to include('request_id' => 'abc', 'job' => 'LoggedJob', 'jid' => '1')
      expect(running(job) { enqueue }['request_id']).to eq('abc')
    end

    it 'is absent from a job that no request started' do
      expect(enqueue).not_to have_key('request_id')
    end

    it 'is on the error of a failed job' do
      config = instance_double(Sidekiq::Config, logger: logger)
      job = { 'class' => 'Wrapper', 'wrapped' => 'LoggedJob', 'jid' => '1', 'request_id' => 'abc' }
      Logs::JobErrorHandler.call(RuntimeError.new('no luck'), { job: job }, config)

      expect(lines.first).to include('level' => 'error', 'request_id' => 'abc', 'job' => 'LoggedJob',
                                     'message' => include('RuntimeError', 'no luck'))
    end
  end
end
