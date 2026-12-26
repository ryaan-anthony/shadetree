# Inside Puma (config/puma.rb), Solid Queue 1.7.2 gives its running jobs back to the queue before it
# waits for their threads when the app stops, so a job caught by a deploy also ran in the new release:
# the same email twice (#773). Wait first; what's still running after shutdown_timeout goes back then.
SolidQueue::AsyncSupervisor.before_shutdown :terminate_gracefully, unless: :standalone?

# Time for a PDF and its email to finish, within the container's stop_timeout (30 s, config/deploy.yml).
SolidQueue.shutdown_timeout = 20.seconds
