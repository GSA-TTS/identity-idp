# frozen_string_literal: true

class AddSocureRiskosEvalIdToDocumentCaptureSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :document_capture_sessions, :socure_riskos_eval_id, :string,
               comment: 'sensitive=false'
  end
end
