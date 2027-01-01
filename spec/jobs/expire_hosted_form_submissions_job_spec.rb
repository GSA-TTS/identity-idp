require 'rails_helper'

RSpec.describe ExpireHostedFormSubmissionsJob do
  let(:now) { Time.zone.now.round }
  let(:analytics) { FakeAnalytics.new }

  before { allow(Analytics).to receive(:new).and_return(analytics) }

  def perform
    described_class.new.perform(now)
  end

  it 'deletes what nobody collected in time, and says what happened to it' do
    due = create(:hosted_form_submission, :submitted, expires_at: now - 1.minute)
    waiting = create(:hosted_form_submission, :submitted, expires_at: now + 1.minute)
    perform

    expect(due.reload).to have_attributes(
      status: 'expired', envelopes: nil, identity_envelopes: nil, expired_at: be_present,
    )
    expect(waiting.reload).to have_attributes(status: 'submitted', envelopes: be_present)
    expect(analytics).to have_logged_event(
      :hosted_form_submissions_expired,
      started_count: 0, expired_count: 1, message_count: 0, deleted_count: 0,
    )
  end

  it 'forgets a form that was started and never sent' do
    started = create(:hosted_form_submission, expires_at: now - 1.minute)
    recent = create(:hosted_form_submission, expires_at: now + 1.minute)
    perform

    expect(HostedFormSubmission.where(id: [started.id, recent.id])).to eq([recent])
  end

  it 'deletes messages that were never collected' do
    due = create(:hosted_form_message, expires_at: now - 1.minute)
    waiting = create(:hosted_form_message, expires_at: now + 1.minute)
    perform

    expect(due.reload).to have_attributes(envelopes: nil, expired_at: be_present)
    expect(waiting.reload).to have_attributes(envelopes: be_present, expired_at: nil)
    expect(analytics).to have_logged_event(
      :hosted_form_submissions_expired, hash_including(message_count: 1)
    )
  end

  it 'deletes an agency’s own copies, whether or not the person has the message' do
    copies = { 'key' => { 'ct' => 'sealed' } }
    due = create(:hosted_form_message, copies:, expires_at: now - 1.minute)
    collected = create(
      :hosted_form_message,
      copies:, envelopes: nil, collected_at: now - 1.day, expires_at: now - 1.minute,
    )
    waiting = create(:hosted_form_message, copies:, expires_at: now + 1.minute)
    perform

    expect(due.reload).to have_attributes(copies: nil, expired_at: be_present)
    expect(collected.reload).to have_attributes(copies: nil, expired_at: nil)
    expect(waiting.reload).to have_attributes(copies:)
  end

  it 'deletes the record of a finished submission after a year, with its messages' do
    old = create(:hosted_form_submission, :acknowledged, submitted_at: now - 366.days)
    create(:hosted_form_message, submission: old, envelopes: nil, collected_at: now)
    recent = create(:hosted_form_submission, :acknowledged, submitted_at: now - 364.days)
    perform

    expect(HostedFormSubmission.all).to eq([recent])
    expect(HostedFormMessage.count).to eq(0)
  end
end
