require 'rails_helper'

RSpec.describe TwoFactor, :concurrency do
  def sign_in_at_once(user, codes)
    barrier = Concurrent::CyclicBarrier.new(codes.size)
    codes.map do |code|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          user_here = User.find(user.id)
          barrier.wait
          Auth::TwoFactorService.sign_in(user_here, code)
        end
      end
    end.map(&:value)
  end

  it 'accepts a code once when several sign-ins send it at the same moment' do
    admin = create(:user, :admin)
    code = ROTP::TOTP.new(admin.two_factor.secret).now

    results = sign_in_at_once(admin, [code] * 4)

    expect(results.count { |result| result[:success] }).to eq(1)
    expect(admin.reload.two_factor.failed_attempts).to be <= 3
  end

  it 'counts every wrong code sent at the same moment' do
    admin = create(:user, :admin)

    sign_in_at_once(admin, ['no such code'] * 4)

    expect(admin.reload.two_factor.failed_attempts).to eq(4)
  end

  it 'makes one second factor when an admin signs in twice at the same moment for the first time' do
    admin = create(:user, :admin_without_two_factor)

    expect(sign_in_at_once(admin, [nil] * 4)).to all(include(reason: :required, setup: be_present))
    expect(described_class.where(user: admin).count).to eq(1)
  end
end
