# frozen_string_literal: true

class IndexDocumentCaptureSessionsOnSocureRiskosEvalId < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :document_capture_sessions,
              :socure_riskos_eval_id,
              unique: true,
              algorithm: :concurrently
  end
end
