require 'rails_helper'

RSpec.describe DocAuth::Socure::Riskos::ImagesRequest do
  let(:documents_url) { 'https://riskos.sandbox.socure.test/api/evaluation/eval-id/documents' }
  let(:folder) { 'user_uploaded/document_verification' }
  let(:passport_book) { false }
  let(:user) { build(:user, uuid: 'user-uuid') }
  let(:analytics) { FakeAnalytics.new }
  let(:files) do
    {
      "#{folder}/documentfrontDoc_Front_1_blob.jpg" => front_image,
      "#{folder}/documentbackDoc_Back_1_blob.jpg" => back_image,
      "#{folder}/Doc_Selfie_1_blob.jpg" => selfie_image,
    }
  end
  let(:front_image) { DocAuthImageFixtures.document_front_image.b }
  let(:back_image) { DocAuthImageFixtures.document_back_image.b }
  let(:selfie_image) { DocAuthImageFixtures.selfie_image.b }

  subject(:result) do
    described_class.new(
      eval_id: 'eval-id',
      reference_id: 'reference-id',
      passport_book:,
      user:,
    ).fetch
  end

  before do
    allow(Analytics).to receive(:new).and_return(analytics)
    stub_request(:get, documents_url).to_return do
      {
        status: 200,
        body: SocureRiskosFixtures.zip(files),
        headers: { 'Content-Type' => 'application/zip' },
      }
    end
  end

  it 'finds each image inside its folder' do
    expect(result).to be_a(Idv::IdvImages)
    expect(result.front.bytes == front_image).to eq(true)
    expect(result.back.bytes == back_image).to eq(true)
    expect(result.selfie.bytes == selfie_image).to eq(true)
    expect(analytics).to have_logged_event(
      :idv_socure_images_requested,
      socure_api: 'riskos',
      http_status: 200,
      user_id: 'user-uuid',
      reference_id: 'reference-id',
      image_types_present: %i[front back selfie],
      passport_book: false,
    )
  end

  context 'with a passport' do
    let(:passport_book) { true }
    let(:files) { { "#{folder}/documentfrontDoc_Front_1_blob.jpg" => front_image } }

    it 'returns the passport image' do
      expect(result.passport.bytes == front_image).to eq(true)
      expect(result.front).to be_nil
    end
  end

  context 'when a reviewer attached files' do
    let(:files) do
      super().merge(
        'case_attachments/documentfrontDoc_Front_1_blob.jpg' => back_image,
        'case_attachments/large.pdf' => 'x' * (described_class::MAX_IMAGE_SIZE + 1),
      )
    end

    it 'ignores them, even if one is larger than an image can be' do
      expect(result.images.map(&:type)).to eq(%i[front back selfie])
      expect(result.front.bytes == front_image).to eq(true)
    end
  end

  shared_examples 'a failed image request' do |status|
    it 'returns a failure and logs the status' do
      expect(result).to include(success: false, errors: { network: true })
      expect(analytics).to have_logged_event(
        :idv_socure_images_requested,
        hash_including(
          { http_status: status, image_types_present: [], socure_api: 'riskos' }.compact,
        ),
      )
    end
  end

  context 'when RiskOS has no images' do
    before { stub_request(:get, documents_url).to_return(status: 204) }

    it_behaves_like 'a failed image request', 204
  end

  context 'when RiskOS does not know the evaluation' do
    before do
      stub_request(:get, documents_url).to_return(
        status: 400,
        body: { error: 'evaluation record not found' }.to_json,
        headers: { 'Content-Type' => 'application/json' },
      )
    end

    it_behaves_like 'a failed image request', 400
  end

  context 'when RiskOS times out' do
    before { stub_request(:get, documents_url).to_timeout }

    it_behaves_like 'a failed image request', nil
  end
end
