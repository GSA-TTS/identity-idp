require 'rails_helper'

RSpec.describe Idv::HowToVerifyPresenter do
  subject(:presenter) do
    Idv::HowToVerifyPresenter.new(
      selfie_check_required:,
      mdl_enabled:,
      clear1_enabled:,
    )
  end

  let(:selfie_check_required) { false }
  let(:mdl_enabled) { false }
  let(:clear1_enabled) { false }

  describe '#clear1_enabled?' do
    it 'is false by default' do
      expect(presenter.clear1_enabled?).to eq(false)
    end

    context 'when clear1 is enabled' do
      let(:clear1_enabled) { true }

      it 'is true' do
        expect(presenter.clear1_enabled?).to eq(true)
      end
    end
  end

  describe 'clear1 copy' do
    it 'returns the designed heading, description, link text and button text' do
      expect(presenter.verify_with_existing_account_text)
        .to eq(t('doc_auth.headings.verify_with_existing_account'))
      expect(presenter.clear1_description).to eq(t('doc_auth.info.verify_with_clear1'))
      expect(presenter.clear1_link_text).to eq(t('doc_auth.info.verify_with_clear1_link_text'))
      expect(presenter.clear1_submit).to eq(t('forms.buttons.verify_with_clear1'))
    end
  end

  describe '#alternatives_instruction' do
    it 'mentions in person when only in person is offered' do
      expect(presenter.alternatives_instruction(post_office_enabled: true))
        .to eq(t('nds.how_to_verify.also_in_person'))
    end

    it 'is nil when no alternative is offered' do
      expect(presenter.alternatives_instruction(post_office_enabled: false)).to be_nil
    end

    context 'when clear1 is enabled' do
      let(:clear1_enabled) { true }

      it 'mentions CLEAR alone or CLEAR and in person' do
        expect(presenter.alternatives_instruction(post_office_enabled: false))
          .to eq(t('nds.how_to_verify.also_clear'))
        expect(presenter.alternatives_instruction(post_office_enabled: true))
          .to eq(t('nds.how_to_verify.also_clear_in_person'))
      end
    end
  end

  describe '#verify_online_description' do
    it 'mentions the passport card' do
      expect(presenter.verify_online_description)
        .to eq(t('doc_auth.info.verify_online_description'))
    end

    context 'when mdl is enabled' do
      let(:mdl_enabled) { true }

      it 'mentions the passport card and mdl' do
        expect(presenter.verify_online_description)
          .to eq(t('doc_auth.info.verify_online_description_mdl_and_passport_card'))
      end
    end
  end

  describe '#post_office_description' do
    context 'when in person passports are enabled' do
      before do
        allow(IdentityConfig.store).to receive(:in_person_passports_enabled).and_return(true)
      end

      it 'does not mention the passport card' do
        expect(presenter.post_office_description)
          .to eq(t('doc_auth.info.verify_online_description'))
      end
    end

    context 'when in person passports are disabled' do
      before do
        allow(IdentityConfig.store).to receive(:in_person_passports_enabled).and_return(false)
      end

      it 'returns the passport not accepted copy' do
        expect(presenter.post_office_description)
          .to eq(t('doc_auth.info.verify_at_post_office_description_passport_html'))
      end
    end
  end

  describe '#verify_online_instruction' do
    context 'when a selfie is required' do
      let(:selfie_check_required) { true }

      it 'returns the selfie instruction' do
        expect(presenter.verify_online_instruction)
          .to eq(t('doc_auth.info.verify_online_instruction_selfie'))
      end
    end

    context 'when a selfie is not required' do
      it 'returns the standard instruction' do
        expect(presenter.verify_online_instruction)
          .to eq(t('doc_auth.info.verify_online_instruction'))
      end
    end
  end
end
