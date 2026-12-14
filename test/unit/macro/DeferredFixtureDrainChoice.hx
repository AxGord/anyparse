package unit.macro;

enum DeferredFixtureDrainChoice {

	@:trail('!')
	Rejected(batch: DeferredFixtureDrain);

	Accepted(batch: DeferredFixtureDrain);

}
