# Keeps the lines of packs/ in the stack traces of the log. By default Rails only keeps app, config, lib and test.
Rails.backtrace_cleaner.remove_silencers!
Rails.backtrace_cleaner.add_silencer { |line| !line.match?(%r{\A(?:\./)?(?:app|config|lib|packs)/}) }
