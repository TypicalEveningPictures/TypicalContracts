# frozen_string_literal: true

RSpec.describe Templates::ProcessDocument do
  describe '.assign_field_roles' do
    let(:template) { Template.new }

    it 'creates the tagged roles in order and strips the tags' do
      fields = [
        { 'name' => '[Company] Partner name', 'type' => 'text' },
        { 'name' => '[Partner] Signature', 'type' => 'text' },
        { 'name' => '[Company] Date signed', 'type' => 'text' }
      ]

      described_class.assign_field_roles(template, fields)

      expect(template.submitters.pluck('name')).to eq(%w[Company Partner])
      expect(fields.pluck('name')).to eq(['Partner name', 'Signature', 'Date signed'])
      expect(fields.pluck('type')).to eq(%w[text signature date])
      expect(fields[2]).to include('readonly' => true, 'default_value' => '{{date}}')
      expect(fields[0]['submitter_uuid']).to eq(template.submitters[0]['uuid'])
      expect(fields[1]['submitter_uuid']).to eq(template.submitters[1]['uuid'])
      expect(fields[0]['preferences']).to include('valign' => 'top', 'font_size' => 10)
    end

    it 'keeps untagged fields on the first role' do
      fields = [{ 'name' => 'Notes', 'type' => 'text' }, { 'name' => '[Partner] Signature', 'type' => 'text' }]

      described_class.assign_field_roles(template, fields)

      expect(template.submitters.size).to eq(2)
      expect(fields[0]['submitter_uuid']).to eq(template.submitters[0]['uuid'])
      expect(fields[0]['name']).to eq('Notes')
    end
  end
end
