from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('content', '0005_lesson_audience_drop_class'),
    ]

    operations = [
        migrations.AddField(
            model_name='lesson',
            name='audience_all',
            field=models.BooleanField(default=False),
        ),
    ]
