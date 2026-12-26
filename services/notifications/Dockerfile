# syntax=docker/dockerfile:1
# check=error=true

# The production image of the notification service: its web server, which also sends the emails, and its migrations.

# The same version as in .ruby-version
ARG RUBY_VERSION=3.4.13
FROM ruby:$RUBY_VERSION-slim AS base

WORKDIR /rails

# jemalloc uses less memory than the default allocator; curl is for the health checks.
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

ENV RAILS_ENV=production \
    BUNDLE_DEPLOYMENT=1 \
    BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_WITHOUT=development:test \
    LD_PRELOAD=/usr/local/lib/libjemalloc.so

# What is needed to build the gems stays in this stage.
FROM base AS build

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

COPY Gemfile Gemfile.lock ./
RUN bundle install && \
    rm -rf ~/.bundle/ "$BUNDLE_PATH"/ruby/*/cache && \
    bundle exec bootsnap precompile -j 1 --gemfile

COPY . .
RUN bundle exec bootsnap precompile -j 1 app/ lib/ config/

FROM base

RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash

COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /rails /rails
# The app may write here and nowhere else, not even to its own code.
RUN mkdir -p log tmp && chown -R rails:rails log tmp

USER 1000:1000

EXPOSE 3400
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
