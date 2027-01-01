require 'rails_helper'

RSpec.describe DeleteExpiredSignInApprovalRequestsJob do
  let(:analytics) { FakeAnalytics.new }

  subject(:job) { described_class.new }

  before { allow(job).to receive(:analytics).and_return(analytics) }

  it 'deletes requests that expired more than a day ago' do
    old = create(:sign_in_approval_request, expires_at: 25.hours.ago)
    recent = create(:sign_in_approval_request, expires_at: 23.hours.ago)
    waiting = create(:sign_in_approval_request)

    job.perform(Time.zone.now)

    expect(SignInApprovalRequest.where(id: [old, recent, waiting])).to contain_exactly(
      recent,
      waiting,
    )
    expect(analytics).to have_logged_event(:sign_in_approval_requests_deleted, deleted_count: 1)
  end
end
