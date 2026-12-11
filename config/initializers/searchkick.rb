# Index creation and bulk imports need more time than interactive searches.
Searchkick.timeout = 30
Searchkick.search_timeout = 2
# Retrying an index creation after a lost response can create the same index twice.
Searchkick.client_options = { retry_on_failure: false }
