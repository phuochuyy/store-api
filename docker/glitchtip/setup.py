# Runs at each start, through `manage.py shell`. Creates what a new GlitchTip asks a person to click
# together, with a fixed key, so that the DSN in docs/operations.md always works.
from uuid import UUID

from allauth.account.models import EmailAddress

from apps.organizations_ext.models import Organization
from apps.projects.models import Project, ProjectKey
from apps.teams.models import Team
from apps.users.models import User

EMAIL = "admin@example.com"

user = User.objects.filter(email=EMAIL).first() or User.objects.create_user(email=EMAIL, password="admin")
EmailAddress.objects.get_or_create(user=user, email=EMAIL, defaults={"primary": True, "verified": True})

organization, _ = Organization.objects.get_or_create(slug="store-api", defaults={"name": "Store API"})
if not organization.users.filter(pk=user.pk).exists():
    organization.add_user(user)

project, created = Project.objects.get_or_create(
    slug="store-api", organization=organization, defaults={"name": "store-api", "platform": "ruby-rails"}
)
team, _ = Team.objects.get_or_create(slug="store-api", organization=organization)
team.members.add(organization.organization_users.get(user=user))
team.projects.add(project)

ProjectKey.objects.filter(project=project).update(public_key=UUID("57043a9157043a9157043a9157043a91"))
print("GlitchTip is ready, with the DSN", ProjectKey.objects.filter(project=project).first().get_dsn())
