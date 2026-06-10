import 'package:equatable/equatable.dart';
import 'package:mosques_app/core/data/cities_data.dart';

abstract class OnboardingState extends Equatable {
  const OnboardingState();

  @override
  List<Object?> get props => [];
}

class OnboardingInitial extends OnboardingState {
  const OnboardingInitial();
}

class OnboardingCountryPicked extends OnboardingState {
  final CountryModel country;
  const OnboardingCountryPicked(this.country);

  @override
  List<Object?> get props => [country];
}

class OnboardingCityPicked extends OnboardingState {
  final CountryModel country;
  final CityModel city;
  const OnboardingCityPicked({required this.country, required this.city});

  @override
  List<Object?> get props => [country, city];
}

class OnboardingSaving extends OnboardingState {
  const OnboardingSaving();
}

class OnboardingDone extends OnboardingState {
  const OnboardingDone();
}
