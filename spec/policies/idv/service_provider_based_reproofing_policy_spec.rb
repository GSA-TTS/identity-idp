# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Idv::ServiceProviderBasedReproofingPolicy do
  let(:active_profile) { nil }
  let(:service_provider) { nil }

  let(:facial_match) { true }
  let(:resolved_authn_context_result) do
    if service_provider
      double(service_provider: service_provider, facial_match?: facial_match)
    end
  end

  subject(:policy) do
    described_class.new(
      active_profile: active_profile,
      service_provider: service_provider,
      resolved_authn_context_result: resolved_authn_context_result,
    )
  end

  describe '#needs_to_reproof?' do
    context 'when there is no active profile and no service provider' do
      it 'returns false' do
        expect(policy.needs_to_reproof?).to eq false
      end
    end

    context 'reproof forcing SP logic' do
      let(:reproof_forcing_issuer) { 'reproof-forcing-sp' }
      let(:other_issuer) { 'other-sp' }
      let(:service_provider) { create(:service_provider, issuer: reproof_forcing_issuer) }
      let(:initiating_sp) { create(:service_provider, issuer: other_issuer) }
      let(:active_profile) do
        create(
          :profile, :active,
          initiating_service_provider_issuer: initiating_sp.issuer
        )
      end

      before do
        allow(IdentityConfig.store).to receive(:reproof_forcing_service_provider)
          .and_return(reproof_forcing_issuer)
      end

      context 'when current SP is the reproof-forcing SP and initiating SP is different' do
        it 'returns true' do
          expect(policy.needs_to_reproof?).to eq true
        end
      end

      context 'when current SP is not the reproof-forcing SP' do
        let(:service_provider) { initiating_sp }

        it 'returns false' do
          expect(policy.needs_to_reproof?).to eq false
        end
      end

      context 'when current SP is the reproof-forcing SP and initiating SP is the same' do
        let(:active_profile) do
          create(
            :profile, :active,
            initiating_service_provider_issuer: reproof_forcing_issuer
          )
        end

        it 'returns false' do
          expect(policy.needs_to_reproof?).to eq false
        end
      end

      context 'when active profile has no initiating service provider' do
        let(:active_profile) do
          create(:profile, :active, initiating_service_provider_issuer: nil)
        end

        it 'returns true because initiating SP is not the reproof-forcing SP' do
          expect(policy.needs_to_reproof?).to eq true
        end
      end

      context 'when the authn context does not require facial match' do
        let(:facial_match) { false }

        it 'returns false' do
          expect(policy.needs_to_reproof?).to eq false
        end
      end
    end

    context 'unsupervised_with_selfie reproofing logic' do
      let(:non_fm_issuer) { 'urn:gov:gsa:openidconnect:non-fm-reproof-sp' }
      let(:service_provider) { create(:service_provider, issuer: non_fm_issuer) }

      before do
        allow(IdentityConfig.store)
          .to receive(:reproof_forcing_service_provider)
          .and_return('')
        allow(IdentityConfig.store)
          .to receive(:reproof_if_not_unsupervised_with_selfie_service_providers)
          .and_return(reproof_if_not_unsupervised_with_selfie_service_providers)
      end

      let(:reproof_if_not_unsupervised_with_selfie_service_providers) { [non_fm_issuer] }

      context 'when the SP is not in reproof_if_not_unsupervised_with_selfie_service_providers' do
        let(:reproof_if_not_unsupervised_with_selfie_service_providers) { ['some-other-issuer'] }
        let(:active_profile) { create(:profile, :active, idv_level: :legacy_unsupervised) }

        it 'returns false' do
          expect(policy.needs_to_reproof?).to eq false
        end
      end

      context 'when the SP is in reproof_if_not_unsupervised_with_selfie_service_providers' do
        context 'when active_profile is nil' do
          let(:active_profile) { nil }

          it 'returns false' do
            expect(policy.needs_to_reproof?).to eq false
          end
        end

        context 'when active_profile is unsupervised_with_selfie (opt-in facial match)' do
          let(:active_profile) { create(:profile, :facial_match_proof) }

          it 'returns false' do
            expect(policy.needs_to_reproof?).to eq false
          end
        end

        context 'when active_profile is an in_person profile' do
          let(:active_profile) { create(:profile, :in_person_verified) }

          it 'returns true' do
            expect(policy.needs_to_reproof?).to eq true
          end
        end

        context 'when active_profile is a proofing_agent profile' do
          let(:active_profile) { create(:profile, :active, idv_level: :proofing_agent) }

          it 'returns true' do
            expect(policy.needs_to_reproof?).to eq true
          end
        end

        context 'when the authn context does not require facial match' do
          let(:facial_match) { false }
          let(:active_profile) { create(:profile, :in_person_verified) }

          it 'returns false' do
            expect(policy.needs_to_reproof?).to eq false
          end
        end
      end
    end

    context 'expired document images reproofing logic' do
      let(:service_provider) { create(:service_provider) }

      let(:document_images_sharing_enabled) { true }

      before do
        allow(IdentityConfig.store)
          .to receive(:document_images_sharing_service_providers)
          .and_return(document_images_sharing_service_providers)
        allow(IdentityConfig.store)
          .to receive(:document_images_sharing_enabled)
          .and_return(document_images_sharing_enabled)
      end

      context 'when the SP is not in document_images_sharing_service_providers' do
        let(:document_images_sharing_service_providers) { ['some-other-issuer'] }
        let(:active_profile) { create(:profile, :facial_match_proof) }

        it 'returns false' do
          expect(policy.needs_to_reproof?).to eq false
        end
      end

      context 'when the SP is in document_images_sharing_service_providers' do
        let(:document_images_sharing_service_providers) { [service_provider.issuer] }
        let(:active_profile) { create(:profile, :facial_match_proof) }
        let(:ttl) { 3.days.to_i }
        let(:retention_cutoff) { ttl.seconds.ago }

        before do
          allow(IdentityConfig.store).to receive(:document_images_ttl_seconds).and_return(ttl)
        end

        context 'when there are no document artifacts' do
          it 'returns true' do
            expect(policy.needs_to_reproof?).to eq true
          end
        end

        context 'when the document artifacts have not expired' do
          before do
            create(
              :document_artifact,
              created_at: retention_cutoff + 1.hour,
              profile: active_profile,
            )
          end

          it 'returns false' do
            expect(policy.needs_to_reproof?).to eq false
          end
        end

        context 'when the document artifacts have expired' do
          before do
            create(
              :document_artifact,
              created_at: retention_cutoff - 1.hour,
              profile: active_profile,
            )
          end

          it 'returns true' do
            expect(policy.needs_to_reproof?).to eq true
          end
        end

        context 'when document images sharing is turned off' do
          let(:document_images_sharing_enabled) { false }

          it 'returns false because reproofing could not produce images to share' do
            expect(policy.needs_to_reproof?).to eq false
          end
        end

        context 'when the profile was verified for this service provider' do
          let(:active_profile) do
            create(
              :profile,
              :active,
              idv_level: :unsupervised_with_selfie,
              initiating_service_provider_issuer: service_provider.issuer,
              verified_at:,
            )
          end

          context 'inside the retention window without document artifacts' do
            # The person just finished reproofing here but no images were stored, e.g.
            # image retrieval failed or has not run yet. Another pass would not add any.
            let(:verified_at) { retention_cutoff + 1.hour }

            it 'returns false so the person is not sent back to reproof' do
              expect(policy.needs_to_reproof?).to eq false
            end

            context 'with expired document artifacts from an earlier verification' do
              before do
                create(
                  :document_artifact,
                  created_at: retention_cutoff - 1.hour,
                  profile: active_profile,
                )
              end

              it 'returns false' do
                expect(policy.needs_to_reproof?).to eq false
              end
            end
          end

          context 'outside the retention window without retained document artifacts' do
            let(:verified_at) { retention_cutoff - 1.hour }

            it 'returns true' do
              expect(policy.needs_to_reproof?).to eq true
            end
          end

          context 'without a verified_at' do
            let(:verified_at) { nil }

            it 'returns true' do
              expect(policy.needs_to_reproof?).to eq true
            end
          end
        end

        context 'when the profile was recently verified for a different service provider' do
          let(:active_profile) do
            create(
              :profile,
              :active,
              idv_level: :unsupervised_with_selfie,
              initiating_service_provider_issuer: 'some-other-issuer',
              verified_at: retention_cutoff + 1.hour,
            )
          end

          it 'returns true because images were never stored for this service provider' do
            expect(policy.needs_to_reproof?).to eq true
          end
        end

        context 'when the request is eligible for identity verification stepdown' do
          let(:resolved_authn_context_result) do
            double(
              service_provider: service_provider,
              facial_match?: facial_match,
              idv_stepdown_eligible?: true,
            )
          end

          it 'still requires reproofing a verified person without retained images' do
            expect(policy.needs_to_reproof?).to eq true
          end
        end
      end
    end
  end

  describe '#reproof_reason' do
    context 'when reproofing is not required' do
      it 'returns nil' do
        expect(policy.reproof_reason).to be_nil
      end
    end

    context 'when reproof_forcing_sp is the cause' do
      let(:reproof_forcing_issuer) { 'reproof-forcing-sp' }
      let(:other_issuer) { 'other-sp' }
      let(:service_provider) { create(:service_provider, issuer: reproof_forcing_issuer) }
      let(:active_profile) do
        create(
          :profile, :active,
          initiating_service_provider_issuer: other_issuer
        )
      end

      before do
        allow(IdentityConfig.store).to receive(:reproof_forcing_service_provider)
          .and_return(reproof_forcing_issuer)
      end

      it 'returns :reproof_forcing_sp' do
        expect(policy.reproof_reason).to eq :reproof_forcing_sp
      end
    end

    context 'when unsupervised_with_selfie reproofing is the cause' do
      let(:non_fm_issuer) { 'urn:gov:gsa:openidconnect:non-fm-reproof-sp' }
      let(:service_provider) { create(:service_provider, issuer: non_fm_issuer) }
      let(:active_profile) { create(:profile, :in_person_verified) }

      before do
        allow(IdentityConfig.store)
          .to receive(:reproof_forcing_service_provider)
          .and_return('')
        allow(IdentityConfig.store)
          .to receive(:reproof_if_not_unsupervised_with_selfie_service_providers)
          .and_return([non_fm_issuer])
      end

      it 'returns :unsupervised_with_selfie_required' do
        expect(policy.reproof_reason).to eq :unsupervised_with_selfie_required
      end
    end
  end
end
