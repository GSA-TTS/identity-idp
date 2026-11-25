require 'rails_helper'

RSpec.describe AbTestAssignment do
  it 'has created_at and updated_at timestamps' do
    assignment = AbTestAssignment.create!(
      experiment: 'test_exp',
      discriminator: 'test_disc',
      bucket: 'test_bucket',
    )

    expect(assignment.created_at).to be_present
    expect(assignment.updated_at).to be_present
  end

  describe '.bucket' do
    subject(:bucket) { AbTestAssignment.bucket(**args) }
    let(:args) { { experiment: 'experiment', discriminator: 'discriminator' } }
    let!(:ab_test_assignment) do
      create(
        :ab_test_assignment,
        experiment: 'experiment',
        discriminator: 'discriminator',
        bucket: 'bucket',
      )
    end

    it 'returns bucket for the matched record' do
      expect(bucket).to eq(:bucket)
    end

    context 'without a matched record' do
      let!(:ab_test_assignment) { nil }

      it { is_expected.to be_nil }
    end
  end

  describe '.opt_out!' do
    let(:args) { { experiment: 'experiment', discriminator: 'discriminator' } }

    it 'creates an opt_out assignment when none exists' do
      expect { described_class.opt_out!(**args) }.to change { described_class.count }.by(1)
      expect(described_class.bucket(**args)).to eq(:opt_out)
    end

    it 'updates an existing assignment' do
      create(:ab_test_assignment, **args, bucket: 'nds')

      expect { described_class.opt_out!(**args) }
        .to change { described_class.find_by(**args).reload.bucket }
        .from('nds').to('opt_out')
    end
  end

  describe '.assign_unless_opted_out!' do
    let(:args) do
      {
        experiment: 'experiment',
        discriminator: 'discriminator',
        bucket: 'nds',
      }
    end

    it 'creates an assignment when none exists' do
      expect { described_class.assign_unless_opted_out!(**args) }
        .to change { described_class.count }.by(1)
      expect(described_class.bucket(**args.except(:bucket))).to eq(:nds)
    end

    it 'updates an existing assignment' do
      create(:ab_test_assignment, **args.except(:bucket), bucket: 'default')

      expect { described_class.assign_unless_opted_out!(**args) }
        .to change { described_class.find_by(**args.except(:bucket)).reload.bucket }
        .from('default').to('nds')
    end

    it 'does not overwrite an opt-out assignment' do
      create(:ab_test_assignment, **args.except(:bucket), bucket: 'opt_out')

      expect(described_class.assign_unless_opted_out!(**args)).to eq(:opt_out)
      expect(described_class.bucket(**args.except(:bucket))).to eq(:opt_out)
    end

    it 'returns the saved bucket when another request saves the assignment first' do
      create(:ab_test_assignment, **args.except(:bucket), bucket: 'opt_out')
      allow(described_class).to receive(:find_or_initialize_by)
        .and_return(described_class.new(**args.except(:bucket)))

      expect(described_class.assign_unless_opted_out!(**args)).to eq(:opt_out)
      expect(described_class.where(**args.except(:bucket)).count).to eq(1)
    end
  end
end
