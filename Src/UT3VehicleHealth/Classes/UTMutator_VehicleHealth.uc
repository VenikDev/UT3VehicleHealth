class UTMutator_VehicleHealth extends UTMutator
	config(VehicleHealth);

var config float HealthMultiplier;
var config bool bAutoHealEnabled;
var config float AutoHealDelaySeconds;
var config float AutoHealHPPerSecond;

struct VehicleHealState
{
	var Vehicle Target;
	var int LastHealth;
	var float LastDamageTime;
	var float RepairRemainder;
};

var array<VehicleHealState> TrackedVehicles;
var float LastHealthUpdate;

// Keep the stock factory's -2 * HealthMax destruction path within a signed int.
const MaxScaledHealth = 1000000000.0;

function bool CheckReplacement(Actor Other)
{
	local Vehicle Ride;
	local VehicleHealState HealState;

	Ride = Vehicle(Other);
	if (Ride != None && UTWeaponPawn(Ride) == None && Ride.Health > 0 && Ride.HealthMax > 0)
	{
		if (HealthMultiplier > 1.0)
		{
			Ride.Health = ScaleHealth(Ride.Health);
			Ride.HealthMax = ScaleHealth(Ride.HealthMax);
		}
		if (bAutoHealEnabled && AutoHealHPPerSecond > 0.0)
		{
			HealState.Target = Ride;
			HealState.LastHealth = Ride.Health;
			HealState.LastDamageTime = WorldInfo.TimeSeconds;
			TrackedVehicles.AddItem(HealState);
			if (!IsTimerActive('UpdateVehicleHealth'))
			{
				LastHealthUpdate = WorldInfo.TimeSeconds;
				SetTimer(0.25, true, 'UpdateVehicleHealth');
			}
		}
	}
	return Super.CheckReplacement(Other);
}

function int ScaleHealth(int BaseHealth)
{
	return Max(BaseHealth, Round(FMin(float(BaseHealth) * HealthMultiplier, MaxScaledHealth)));
}

function UpdateVehicleHealth()
{
	local int Index, MissingHealth, RestoredHealth;
	local float Now, Delay, DamageTime, RepairSeconds, RepairCredit;
	local Vehicle Ride;
	local UTVehicle UTRide;

	Now = WorldInfo.TimeSeconds;
	Delay = FMax(0.0, AutoHealDelaySeconds);
	for (Index = TrackedVehicles.Length - 1; Index >= 0; Index--)
	{
		Ride = TrackedVehicles[Index].Target;
		UTRide = UTVehicle(Ride);
		if (Ride == None || Ride.bDeleteMe || Ride.Health <= 0 || (UTRide != None && UTRide.bDeadVehicle))
		{
			TrackedVehicles.Remove(Index, 1);
			continue;
		}

		DamageTime = TrackedVehicles[Index].LastDamageTime;
		if (Ride.Health < TrackedVehicles[Index].LastHealth)
		{
			DamageTime = Now;
		}
		// The stock hit record also catches damage masked by repair between samples.
		if (UTRide != None && UTRide.LastTakeHitInfo.Damage > 0)
		{
			DamageTime = FMax(DamageTime, GetVehicleHitTime(UTRide));
		}
		if (DamageTime > TrackedVehicles[Index].LastDamageTime)
		{
			TrackedVehicles[Index].LastDamageTime = DamageTime;
			TrackedVehicles[Index].RepairRemainder = 0.0;
		}

		MissingHealth = Ride.HealthMax - Ride.Health;
		RepairSeconds = Now - FMax(LastHealthUpdate, DamageTime + Delay);
		if (MissingHealth <= 0)
		{
			TrackedVehicles[Index].RepairRemainder = 0.0;
		}
		else if (RepairSeconds > 0.0)
		{
			RepairCredit = FMin(float(MissingHealth),
				TrackedVehicles[Index].RepairRemainder + RepairSeconds * AutoHealHPPerSecond);
			RestoredHealth = Min(MissingHealth, int(RepairCredit));
			TrackedVehicles[Index].RepairRemainder = RepairCredit - float(RestoredHealth);
			if (RestoredHealth > 0)
			{
				Ride.Health += RestoredHealth;
				Ride.bForceNetUpdate = true;
				if (UTRide != None)
				{
					UTRide.ApplyMorphHeal(RestoredHealth);
					UTRide.CheckDamageSmoke();
				}
			}
		}
		TrackedVehicles[Index].LastHealth = Ride.Health;
	}
	LastHealthUpdate = Now;
	if (TrackedVehicles.Length == 0)
	{
		ClearTimer('UpdateVehicleHealth');
	}
}

function float GetVehicleHitTime(UTVehicle Ride)
{
	local class<UTDamageType> HitType;

	HitType = class<UTDamageType>(Ride.LastTakeHitInfo.DamageType);
	if (HitType == None)
	{
		HitType = class'UTDamageType';
	}
	// UT3 stores the effect expiry. Subtract its duration to recover the hit time.
	return Ride.LastTakeHitTimeout - HitType.static.GetHitEffectDuration(Ride, Ride.LastTakeHitInfo.Damage);
}

defaultproperties
{
	HealthMultiplier=2.0
	bAutoHealEnabled=false
	AutoHealDelaySeconds=10.0
	AutoHealHPPerSecond=25.0
	GroupNames(0)="VEHICLEHEALTH"
	bExportMenuData=true
}
