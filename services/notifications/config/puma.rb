threads_count = ENV.fetch('RAILS_MAX_THREADS', 3)
threads threads_count, threads_count
port ENV.fetch('PORT', 3400)

# Sends the emails, next to the web server.
plugin :solid_queue
