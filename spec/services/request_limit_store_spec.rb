# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RequestLimitStore do
  include ActiveSupport::Testing::TimeHelpers

  it 'uses expiring local counters while Redis is down and returns to the shared count on recovery' do
    shared = instance_double(ActiveSupport::Cache::RedisCacheStore)
    allow(shared).to receive(:increment).with('key', 1, expires_in: 60).and_return(nil, nil, nil, 12)
    store = described_class.new(shared)
    expect(store.increment('key', 1, expires_in: 60)).to eq(1)
    expect(store.increment('key', 1, expires_in: 60)).to eq(2)
    travel 61.seconds
    expect(store.increment('key', 1, expires_in: 60)).to eq(1)
    expect(store.increment('key', 1, expires_in: 60)).to eq(12)
  end
end
