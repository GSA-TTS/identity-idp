require 'rails_helper'

RSpec.describe DeleteUnansweredRepresentativeRequestsJob do
  it 'deletes requests that ran out, and nothing that was approved' do
    analytics = FakeAnalytics.new
    allow(Analytics).to receive(:new).and_return(analytics)
    unanswered = create(:representative_grant, expires_at: 1.minute.ago)
    kept = [
      create(:representative_grant),
      create(:representative_grant, :approved, expires_at: 1.minute.ago),
    ]

    described_class.perform_now(Time.zone.now)

    expect(RepresentativeGrant.all).to match_array(kept)
    expect(RepresentativeGrant.exists?(unanswered.id)).to eq(false)
    expect(analytics).to have_logged_event(:representative_requests_deleted, count: 1)
  end
end
