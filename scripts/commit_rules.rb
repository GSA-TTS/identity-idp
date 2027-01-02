#!/usr/bin/env ruby
# frozen_string_literal: true

# Checks commits against CONTRIBUTING.md before they leave your computer. The Git hooks in .githooks
# run it, and `make hooks` turns them on. It needs nothing but Ruby and Git, except for the linters
# it runs on the files you staged.
#
#   scripts/commit_rules.rb commit-msg FILE
#   scripts/commit_rules.rb pre-commit
#   scripts/commit_rules.rb pre-push < refs

require 'English'
require 'open3'
require 'yaml'
require_relative 'changelog_check'

module CommitRules
  MAIN = 'main'
  NO_COMMIT = /\A0+\z/
  LOCALES = %w[en es fr zh].freeze

  # Each push runs about two and a half hours of tests across the CI machines.
  MAX_NEW_COMMITS = 5

  TICKET = /\A(?:\[?[a-z]{2,}-\d+\]?[:,]?\s+)+/i
  SCOPE = /\A[\w -]+(?:\([^)]*\))?!?:\s+/
  TRAILER = /\A(?:changelog|co-authored-by|signed-off-by|reviewed-by|[a-z]+-[a-z-]+):/i

  PLACEHOLDERS = /\A(?:
    wip | tmp | temp | test(?:ing|s)? | stuff | changes? | updates? | fix(?:es|ed)? | fixups? |
    lint(?:ing|er)? | rubocop | typos? | oops | try(?:\sagain)? | more | misc | cleanup | save |
    address(?:es|ed)?\s(?:the\s)?(?:pr\s|review\s)?(?:comments?|feedback) |
    (?:fix(?:es|ed)?|update)\s(?:the\s)?(?:lint(?:ing|er)?|tests?|specs?|ci|build|typos?)
  )\W*\z/xi

  VERBS = %w[
    add adjust allow bump change clean convert correct create delete disable document drop enable
    ensure extract fix handle hide implement improve include increase introduce make merge migrate
    move prevent reduce refactor remove rename replace require restore return revert send show
    simplify skip sort split stop support switch test track translate update upgrade use
    validate
  ].freeze
  IRREGULAR = { 'made' => 'make', 'hid' => 'hide', 'hidden' => 'hide', 'sent' => 'send' }.freeze

  # @return [Hash{String => String}] forms to avoid, with what to write instead
  VERB_FORMS = VERBS.each_with_object(IRREGULAR.dup) do |verb, forms|
    stem = verb.delete_suffix('e')
    doubled = stem + stem[-1]
    plural = verb.match?(/(?:s|x|sh|ch)\z/) ? "#{verb}es" : "#{verb}s"
    past = verb.sub(/([^aeiou])y\z/, '\1i')
    plural = "#{past}es" if past != verb
    [plural, "#{past.delete_suffix('e')}ed", "#{stem}ing", "#{doubled}ed", "#{doubled}ing"]
      .each { |form| forms[form] = verb }
  end.freeze

  module_function

  # @return [Array<String>] what to change, or an empty list
  def message_problems(message)
    lines = message.lines(chomp: true)
      .take_while { |line| !line.start_with?('# ---', 'diff --git') }
      .reject { |line| line.start_with?('#') }
    lines.shift while lines.first&.strip&.empty?
    summary = lines.first.to_s.strip
    return ['Write a summary.'] if summary.empty?
    return [] if generated?(summary)

    [
      *summary_problems(summary),
      *body_problems(lines.drop(1)),
      *changelog_problems(lines),
    ]
  end

  def generated?(summary)
    summary.match?(/\A(?:Merge |Revert |Reapply |fixup! |squash! |amend! )/)
  end

  def summary_problems(summary)
    topic = summary.sub(TICKET, '').sub(SCOPE, '').sub(TICKET, '')
    return ["\"#{summary}\" doesn't say what changed."] if topic.match?(PLACEHOLDERS)

    first_word = topic[/\A[a-z]+/i].to_s
    instead = VERB_FORMS[first_word.downcase]
    return [] if !instead
    instead = instead.capitalize if first_word.match?(/\A[A-Z]/)
    ["Write the summary as an instruction: \"#{instead}\", not \"#{first_word}\"."]
  end

  def body_problems(body)
    return ['Leave an empty line under the summary.'] if !body.first.to_s.strip.empty?
    explanation = body.reject { |line| line.strip.empty? || line.match?(TRAILER) }
    return [] if explanation.any?
    ['Under the summary, say why this change is needed.']
  end

  def changelog_problems(lines)
    lines.grep(/\A(?:\* )?changelog:/i).filter_map do |line|
      change = CHANGELOG_REGEX.match(line)
      if !change
        "Write the changelog line as \"changelog: Category, Subcategory, Description\": #{line}"
      elsif !closest_change_category(change)
        "\"#{change[:category]}\" isn't a changelog category. Use #{CATEGORIES.join(', ')}."
      end
    end
  end

  def commit_msg(path)
    message_problems(File.read(path))
  end

  def pre_commit
    return ["Make a branch first. Changes reach #{MAIN} through a pull request."] if branch == MAIN

    files = staged_files
    return [] if files.empty?
    [*conflict_problems(files), *spec_name_problems(files), *locale_problems(files)]
      .then { |problems| problems.empty? ? lint_problems(files) : problems }
  end

  def branch
    git('symbolic-ref', '--quiet', '--short', 'HEAD').strip
  end

  def staged_files
    git('diff', '--cached', '--name-only', '--diff-filter=ACMR', '-z').split("\0")
  end

  def conflict_problems(files)
    found = git('grep', '--cached', '-lE', '^(<{7}|>{7}) ', '--', *files)
    found.lines(chomp: true).map { |file| "#{file} still has conflict markers." }
  end

  def spec_name_problems(files)
    files.filter_map do |file|
      if file.match?(%r{\Aspec/[^/]+/.+\.rb\z}) && !file.end_with?('_spec.rb') &&
         !file.match?(%r{\Aspec/(?:factories|support)/|/previews/})
        "#{file} should end in _spec.rb."
      elsif file.match?(%r{\Aapp/javascript/packages/.+(?<!\.)spec\.[jt]sx?\z})
        "#{file} should end in .spec.ts or .spec.tsx."
      end
    end
  end

  # Text that is in some languages and not in others.
  def locale_problems(files)
    directories = files.filter_map do |file|
      file[%r{\A(config/locales/(?:(?!transliterate).+/)?)(?:en|es|fr|zh)\.yml\z}, 1]
    end
    directories.uniq.flat_map do |directory|
      keys = LOCALES.to_h do |locale|
        content = git('show', ":#{directory}#{locale}.yml")
        [locale, flat_keys(YAML.safe_load(content, aliases: true)&.fetch(locale, nil))]
      end
      LOCALES.filter_map do |locale|
        missing = keys.values.reduce(:|) - keys[locale]
        next if missing.empty?
        "#{directory}#{locale}.yml is missing #{missing.first(3).join(', ')}" \
          "#{" and #{missing.size - 3} more" if missing.size > 3}."
      end
    end
  end

  # Languages count differently, so "one" and "other" are one piece of text.
  def flat_keys(value, prefix = nil)
    return [prefix].compact if !value.is_a?(Hash) || value.key?('other')
    value.flat_map { |key, child| flat_keys(child, [prefix, key].compact.join('.')) }
  end

  def lint_problems(files)
    existing = files.select { |file| File.file?(file) }
    commands = {
      'RuboCop' => [
        %w[bundle exec rubocop --force-exclusion --format quiet],
        existing.grep(/(?:\.(?:rb|rake)|\AGemfile|\ARakefile)\z/),
      ],
      'ERB Lint' => [
        %w[bundle exec erb_lint],
        existing.grep(%r{\Aapp/(?:views|components)/.+\.erb\z}),
      ],
      'ESLint' => [%w[npx --no-install eslint --quiet], existing.grep(/\.[cm]?[jt]sx?\z/)],
      'Stylelint' => [%w[npx --no-install stylelint], existing.grep(%r{\Aapp/.+\.scss\z})],
    }
    commands
      .select { |_name, (_command, matching)| matching.any? }
      .map { |name, (command, matching)| Thread.new { lint(name, command, matching) } }
      .filter_map(&:value)
  end

  def lint(name, command, files)
    output, status = Open3.capture2e(*command, *files)
    "#{name}:\n#{output.strip}" if !status.success?
  rescue Errno::ENOENT
    "#{name} isn't installed. Run `make setup`."
  end

  # @param refs [String] what Git gives the hook: local ref, local commit, remote ref, remote commit
  def pre_push(refs, remote: 'origin')
    refs.lines.reject { |line| line.strip.empty? }.flat_map do |line|
      _local_ref, commit, remote_ref, remote_commit = line.split
      next [] if commit.match?(NO_COMMIT) || !remote_ref.start_with?('refs/heads/')
      if remote_ref == "refs/heads/#{MAIN}"
        next ["Open a pull request instead of pushing to #{MAIN}."]
      end
      push_problems(commit:, remote_commit:, remote:)
    end
  end

  def push_problems(commit:, remote_commit:, remote:)
    main = "#{remote}/#{MAIN}"
    return [] if !commit?(main)
    # Not what the remote already has, such as the branches below this one in a stack.
    fresh = ['--not', "--remotes=#{remote}"]
    fresh << remote_commit if commit?(remote_commit)

    [
      *unfinished_problems(log(commit, '--no-merges', *fresh)),
      *amount_problems(log(commit, '--no-merges', *fresh)),
      *merge_problems(commit, main, fresh),
      *changelog_missing_problems(commit, main),
    ]
  end

  def unfinished_problems(commits)
    commits.filter_map do |sha, summary|
      if summary.match?(/\A(?:fixup|squash|amend)! /)
        "#{sha} is waiting to be squashed. Run `git rebase --autosquash` first: #{summary}"
      elsif !generated?(summary)
        problem = summary_problems(summary).first
        "#{sha}: #{problem}" if problem
      end
    end
  end

  def amount_problems(commits)
    return [] if commits.size <= MAX_NEW_COMMITS
    ["This push has #{commits.size} new commits. Squash related ones together until there are " \
      "#{MAX_NEW_COMMITS} or fewer."]
  end

  # Merging main in when nothing conflicts makes CI start over and can drop an approval.
  def merge_problems(commit, main, fresh)
    log(commit, '--merges', '--first-parent', *fresh).filter_map do |sha, _summary|
      ours, theirs, *others = git('rev-parse', "#{sha}^@").split
      next if others.any? || !ancestor?(theirs, main)
      next if !clean_merge?(ours, theirs)
      "#{sha} merges #{MAIN}, which had no conflicts with this branch. Leave it out, so CI " \
        "doesn't start over."
    end
  end

  def changelog_missing_problems(commit, main)
    return [] if log(commit, '--not', main).empty?
    return [] if commit_messages_contain_skip_changelog?(main, commit)
    return [] if generate_changelog(get_git_log(main, commit)).any?
    ['No commit has a changelog line, such as "changelog: Bug Fixes, Sign in, Keep the email ' \
      'address after an error".']
  end

  # @return [Array<(String, String)>] short commit and summary
  def log(*args)
    git('log', '--format=%h%x09%s', *args).lines(chomp: true).map { |line| line.split("\t", 2) }
  end

  def commit?(name)
    system('git', 'cat-file', '-e', "#{name}^{commit}", out: File::NULL, err: File::NULL)
  end

  def ancestor?(commit, descendant)
    system('git', 'merge-base', '--is-ancestor', commit, descendant)
  end

  def clean_merge?(ours, theirs)
    command = %w[git merge-tree --write-tree]
    system(*command, ours, theirs, out: File::NULL, err: File::NULL)
  end

  def git(*args)
    Open3.capture2('git', *args, err: File::NULL).first
  end

  def run(hook, args, input)
    problems = case hook
               when 'commit-msg' then commit_msg(args.fetch(0))
               when 'pre-commit' then pre_commit
               when 'pre-push' then pre_push(input.read, remote: args.fetch(0, 'origin'))
               else abort "Unknown hook: #{hook}"
               end
    return true if problems.empty?

    warn "\nNot #{hook == 'pre-push' ? 'pushed' : 'committed'}:\n\n"
    problems.each { |problem| warn "- #{problem.gsub("\n", "\n  ")}" }
    warn "\nThe rules are in CONTRIBUTING.md. If one is wrong here, add --no-verify."
    if hook == 'commit-msg'
      warn "Your message is saved in #{args.fetch(0)}."
    end
    false
  end
end

exit CommitRules.run(ARGV.first, ARGV.drop(1), $stdin) if __FILE__ == $PROGRAM_NAME
