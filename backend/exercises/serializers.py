from rest_framework import serializers
from .models import PersonalizedExercise


class ExerciseSerializer(serializers.ModelSerializer):
    class Meta:
        model = PersonalizedExercise
        fields = ['id', 'error_category', 'proficiency_band', 'prompt', 'options', 'status', 'created_at']


class ExerciseCompleteSerializer(serializers.Serializer):
    student_answer = serializers.CharField()
