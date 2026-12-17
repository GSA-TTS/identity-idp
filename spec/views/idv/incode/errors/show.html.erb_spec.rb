# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'idv/incode/errors/show.html.erb' do
  include Devise::Test::ControllerHelpers

  let(:remaining_submit_attempts) { 3 }
  let(:try_again_path) { idv_incode_document_capture_path }

  before do
    assign(:remaining_submit_attempts, remaining_submit_attempts)
    assign(:try_again_path, try_again_path)
    assign(:step_indicator_steps, Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS)
    allow(view).to receive(:nds_layout?).and_return(false)
  end

  it 'renders the doc auth failure heading, remaining attempts, and try again link' do
    render template: 'idv/incode/errors/show'

    expect(rendered).to have_content(t('doc_auth.headers.unreadable_id'))
    expect(rendered).to have_content(t('doc_auth.errors.unreadable_id'))
    expect(rendered).to have_content(
      strip_tags(t('doc_auth.rate_limit_warning_html', count: remaining_submit_attempts)),
    )
    expect(rendered).to have_link(t('idv.failure.button.warning'), href: try_again_path)
  end
end
