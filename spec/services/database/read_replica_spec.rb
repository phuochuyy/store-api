require 'rails_helper'

RSpec.describe Database::ReadReplica do
  before { described_class.forget }
  after { described_class.forget }

  def role = ActiveRecord::Base.current_role

  def configure(host = '127.0.0.1')
    stub_const('ENV', ENV.to_h.merge('DATABASE_REPLICA_HOST' => host))
  end

  # The test database plays the replica, over connections of its own. `config` can point them somewhere else.
  def connect_replica(**config)
    settings = ActiveRecord::Base.configurations.configs_for(env_name: 'test', name: 'primary_replica',
                                                             include_hidden: true).configuration_hash.merge(config)
    db_config = ActiveRecord::DatabaseConfigurations::HashConfig.new('test', 'primary_replica', settings)
    ActiveRecord::Base.connection_handler.establish_connection(db_config, role: :reading)
  end

  def disconnect_replica
    ActiveRecord::Base.connection_handler.remove_connection_pool('ActiveRecord::Base', role: :reading)
  end

  describe 'without a replica' do
    it 'reads from the primary, and refuses to write as the replica would' do
      expect(described_class.read { role }).to eq(:writing)
      expect { described_class.read { create(:brand) } }.to raise_error(ActiveRecord::ReadOnlyError)
    end

    it 'counts an empty host as none' do
      configure('')

      expect(described_class).not_to be_usable
    end
  end

  describe 'with a replica', :concurrency do
    before { configure }
    after { disconnect_replica }

    it 'reads from it, and goes back to the primary afterwards' do
      connect_replica
      brand = create(:brand)

      expect(described_class.read { [role, Brand.all.to_a] }).to eq([:reading, [brand]])
      expect { described_class.read { create(:brand) } }.to raise_error(ActiveRecord::ReadOnlyError)
      expect(role).to eq(:writing)
    end

    it 'uses the primary while the replica is behind, or gets nothing from the primary' do
      connect_replica

      { 'SELECT 6' => :writing, 'SELECT NULL' => :writing, 'SELECT 1.5' => :reading }.each do |lag, expected|
        stub_const("#{described_class}::LAG", lag)
        described_class.forget
        expect(described_class.read { role }).to eq(expected)
      end
    end

    it 'uses the primary when the replica does not answer, and asks again only after a while' do
      connect_replica(port: 1)
      allow(Rails.logger).to receive(:warn)

      3.times { expect(described_class.read { role }).to eq(:writing) }
      expect(Rails.logger).to have_received(:warn).with(/issue connecting/).once

      disconnect_replica
      connect_replica
      allow(Process).to(receive(:clock_gettime).and_wrap_original { |clock, *args| clock.call(*args) + 5 })
      expect(described_class.read { role }).to eq(:reading)
    end

    it 'turns to the primary as soon as the connection breaks' do
      connect_replica

      expect { described_class.read { raise ActiveRecord::ConnectionFailed } }
        .to raise_error(ActiveRecord::ConnectionFailed)
      expect(described_class.read { role }).to eq(:writing)
    end
  end
end
