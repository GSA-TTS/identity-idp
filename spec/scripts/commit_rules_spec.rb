require 'spec_helper'
require 'tmpdir'
require 'open3'
require_relative '../../scripts/commit_rules'

RSpec.describe CommitRules do
  describe '.message_problems' do
    subject(:problems) { described_class.message_problems(message) }

    let(:message) { "#{summary}\n\n#{body}\n" }
    let(:summary) { 'LG-1234 Keep the email address after an error' }
    let(:body) { "People had to type it again.\n\nchangelog: Bug Fixes, Sign in, Keep the email" }

    it { is_expected.to eq([]) }

    ['wip', 'WIP!', 'fix', 'Fix tests', 'update', 'lint', 'Address PR comments',
     'LG-1234 fix specs'].each do |placeholder|
      context "with the summary #{placeholder.inspect}" do
        let(:summary) { placeholder }

        it { is_expected.to eq(["\"#{placeholder}\" doesn't say what changed."]) }
      end
    end

    {
      'Added a link' => 'Write the summary as an instruction: "Add", not "Added".',
      'fixes the link' => 'Write the summary as an instruction: "fix", not "fixes".',
      'LG-12: Removing a link' => 'Write the summary as an instruction: "Remove", not "Removing".',
      'feat(x): stopped it' => 'Write the summary as an instruction: "stop", not "stopped".',
      'Simplifies sign in' => 'Write the summary as an instruction: "Simplify", not "Simplifies".',
    }.each do |text, problem|
      context "with the summary #{text.inspect}" do
        let(:summary) { text }

        it { is_expected.to eq([problem]) }
      end
    end

    ['Address a crash on sign in', 'Fix tests that fail at midnight',
     'Process forms once'].each do |ok|
      context "with the summary #{ok.inspect}" do
        let(:summary) { ok }

        it { is_expected.to eq([]) }
      end
    end

    context 'with only trailers under the summary' do
      let(:body) { "changelog: Internal, Tests, Speed up\nCo-Authored-By: A <a@example.com>" }

      it { is_expected.to eq(['Under the summary, say why this change is needed.']) }
    end

    context 'with text right under the summary' do
      let(:message) { "#{summary}\n#{body}" }

      it { is_expected.to eq(['Leave an empty line under the summary.']) }
    end

    context 'with a changelog category that does not exist' do
      let(:body) { "Why\n\nchangelog: Improvements, Sign in, Keep the email" }

      it { is_expected.to contain_exactly(/"Improvements" isn't a changelog category/) }
    end

    context 'with a changelog line in the wrong format' do
      let(:body) { "Why\n\nchangelog: Internal" }

      it { is_expected.to contain_exactly(/Write the changelog line as/) }
    end

    context 'with a message Git wrote' do
      let(:message) { "Merge branch 'main' into my-branch\n" }

      it { is_expected.to eq([]) }
    end

    context 'with comments and no text' do
      let(:message) { "\n# Please enter the commit message\n" }

      it { is_expected.to eq(['Write a summary.']) }
    end
  end

  context 'in a repository' do
    around do |example|
      Dir.mktmpdir do |directory|
        Dir.chdir(directory) do
          git('init', '--quiet', '--initial-branch=main')
          git('config', 'user.name', 'Example')
          git('config', 'user.email', 'example@example.com')
          git('config', 'core.hooksPath', '/dev/null')
          commit('Start', 'README.md' => "one\n")
          git('update-ref', 'refs/remotes/origin/main', 'HEAD')
          git('switch', '--quiet', '--create', 'feature')
          example.run
        end
      end
    end

    def git(*args)
      output, status = Open3.capture2e('git', *args)
      raise output if !status.success?
      output.strip
    end

    def write(files)
      files.each do |path, content|
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, content)
      end
      git('add', '--all')
    end

    def commit(message, files)
      write(files)
      git('commit', '--quiet', '--message', message)
      git('rev-parse', 'HEAD')
    end

    def push_problems(since: '0' * 40)
      head = git('rev-parse', 'HEAD')
      described_class.pre_push("refs/heads/feature #{head} refs/heads/feature #{since}\n")
    end

    describe 'the hooks' do
      let(:hooks) { File.expand_path('../../.githooks', __dir__) }
      let(:bin) { File.expand_path('bin') }
      let(:environment) { { 'GIT_CONFIG_GLOBAL' => File.expand_path('global') } }

      def script(path, content)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, "#!/bin/sh\n#{content}\n")
        File.chmod(0o755, path)
      end

      def run_hook(name, *args, **)
        Open3.capture2e(environment, File.join(hooks, name), *args, **)
      end

      it "runs a person's own hooks first, and stops when one fails" do
        script('global-hooks/pre-push', 'echo "global: $(cat)"')
        script('.git/hooks/pre-push', 'echo "own: $(cat)"; exit 3')
        git('config', '--file', 'global', 'core.hooksPath', File.expand_path('global-hooks'))

        output, status = run_hook('pre-push', stdin_data: "refs\n")

        expect(output).to eq("global: refs\nown: refs\n")
        expect(status.exitstatus).to eq(3)
      end

      it 'skips the checks when Ruby is too old' do
        script('bin/ruby', 'exit 1')
        environment['PATH'] = "#{bin}:#{ENV['PATH']}"

        output, status = run_hook('commit-msg', 'message')

        expect(output).to include('they need Ruby 3 or later')
        expect(status).to be_success
      end
    end

    describe '.pre_commit' do
      it 'refuses a commit to main' do
        git('switch', '--quiet', 'main')

        expect(described_class.pre_commit).to contain_exactly(/Make a branch first/)
      end

      it 'finds conflict markers and names to change' do
        write(
          'notes.txt' => "<<<<<<< HEAD\nours\n=======\ntheirs\n>>>>>>> main\n",
          'spec/models/user.rb' => '',
          'spec/support/helper.rb' => '',
          'app/javascript/packages/a/a-spec.ts' => '',
        )

        expect(described_class.pre_commit).to contain_exactly(
          'notes.txt still has conflict markers.',
          'spec/models/user.rb should end in _spec.rb.',
          'app/javascript/packages/a/a-spec.ts should end in .spec.ts or .spec.tsx.',
        )
      end

      it 'finds text that is missing in a language' do
        text = { 'greeting' => 'Hi', 'count' => { 'one' => '1', 'other' => '%{count}' } }
        write(
          'config/locales/en.yml' => { 'en' => text }.to_yaml,
          'config/locales/es.yml' => { 'es' => text }.to_yaml,
          'config/locales/fr.yml' => { 'fr' => text.except('greeting') }.to_yaml,
          'config/locales/zh.yml' => { 'zh' => text.merge('count' => { 'other' => '1' }) }.to_yaml,
        )

        expect(described_class.pre_commit).to eq(['config/locales/fr.yml is missing greeting.'])
      end

      it 'reports what a linter finds in the staged files' do
        write('app/a.rb' => '', 'notes.txt' => '')
        allow(Open3).to receive(:capture2e).and_call_original
        expect(Open3).to receive(:capture2e).with(
          'bundle', 'exec', 'rubocop',
          any_args
        ) do |*command|
          expect(command.last).to eq('app/a.rb')
          ["app/a.rb:1: C: Something\n", instance_double(Process::Status, success?: false)]
        end

        expect(described_class.pre_commit).to eq(["RuboCop:\napp/a.rb:1: C: Something"])
      end

      it 'passes when there is nothing to change' do
        write('notes.txt' => 'Hello')

        expect(described_class.pre_commit).to eq([])
      end
    end

    describe '.pre_push' do
      let(:changelog) { "\n\nWhy\n\nchangelog: Internal, Tests, Add one" }

      it 'passes a few finished commits with a changelog line' do
        commit("Add one#{changelog}", 'a' => '1')
        commit('Add two', 'b' => '1')

        expect(push_problems).to eq([])
      end

      it 'needs a changelog line' do
        commit('Add one', 'a' => '1')

        expect(push_problems).to contain_exactly(/No commit has a changelog line/)
      end

      it 'accepts [skip changelog]' do
        commit("Add one\n\n[skip changelog]", 'a' => '1')

        expect(push_problems).to eq([])
      end

      it 'refuses unfinished commits' do
        commit("Add one#{changelog}", 'a' => '1')
        commit('fixup! Add one', 'a' => '2')
        commit('wip', 'a' => '3')

        expect(push_problems).to contain_exactly(
          /waiting to be squashed/,
          /doesn't say what changed/,
        )
      end

      it 'refuses more than five new commits, and counts only new ones' do
        pushed = commit("Add one#{changelog}", 'a' => '1')
        6.times { |index| commit("Add #{index}", 'b' => index.to_s) }

        expect(push_problems).to contain_exactly(/This push has 7 new commits/)
        expect(push_problems(since: pushed)).to contain_exactly(/This push has 6 new commits/)
        expect(push_problems(since: git('rev-parse', 'HEAD~1'))).to eq([])
      end

      it 'does not count the branches below it in a stack' do
        below = commit("Add one#{changelog}", 'a' => '1')
        git('update-ref', 'refs/remotes/origin/below', below)
        5.times { |index| commit("Add #{index}", 'b' => index.to_s) }

        expect(push_problems).to eq([])
      end

      it 'refuses a merge of main that had no conflict' do
        commit("Add one#{changelog}", 'a' => '1')
        move_main('b' => '1')
        git('merge', '--quiet', '--no-edit', 'origin/main')

        expect(push_problems).to contain_exactly(/merges main, which had no conflicts/)
      end

      it 'accepts a merge of main that resolved a conflict' do
        commit("Add one#{changelog}", 'README.md' => "two\n")
        move_main('README.md' => "three\n")
        expect { git('merge', '--quiet', '--no-edit', 'origin/main') }.to raise_error(/CONFLICT/)
        commit("Merge branch 'main' into feature", 'README.md' => "four\n")

        expect(push_problems).to eq([])
      end

      it 'refuses a push to main' do
        head = git('rev-parse', 'HEAD')

        expect(described_class.pre_push("refs/heads/a #{head} refs/heads/main #{head}\n"))
          .to contain_exactly(/Open a pull request/)
      end

      it 'ignores a branch being deleted, and a push with nothing in it' do
        deletion = "(delete) #{'0' * 40} refs/heads/a #{'1' * 40}\n"

        expect(described_class.pre_push(deletion)).to eq([])
        expect(described_class.pre_push("\n")).to eq([])
      end

      def move_main(files)
        git('switch', '--quiet', 'main')
        sha = commit('Change main', files)
        git('update-ref', 'refs/remotes/origin/main', sha)
        git('switch', '--quiet', 'feature')
      end
    end
  end
end
