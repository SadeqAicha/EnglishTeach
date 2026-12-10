from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('content', '0002_lesson'),
    ]

    operations = [
        migrations.AddField(
            model_name='announcement',
            name='published',
            field=models.BooleanField(default=True),
        ),
        migrations.AddField(
            model_name='announcement',
            name='published_at',
            field=models.DateTimeField(blank=True, null=True),
        ),
    ]
