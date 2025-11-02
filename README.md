# Grid-Outage-Index-Cover

## Overview

Grid-Outage-Index-Cover is a parametric insurance system built on the Stacks blockchain using Clarity smart contracts. It provides automated municipal cover for weather-driven power outages, enabling utilities and municipalities to receive immediate payouts when grid disruption indices exceed predefined thresholds.

## System Description

This system implements a decentralized parametric insurance mechanism that responds to power grid outages caused by severe weather events. Unlike traditional insurance that requires claims processing, this system automatically triggers payouts based on objective, oracle-fed data about outage severity and storm conditions.

### Core Components

The system consists of three interconnected smart contracts:

1. **Outage Duration Oracle** - Tracks feeder-level reliability metrics (SAIDI/SAIFI-style) from grid telemetry
2. **Storm Severity Oracle** - Monitors composite weather indices including wind speed, ice accretion, and lightning activity
3. **Resilience Payouts** - Executes automated payouts when indices breach coverage caps

## Use Cases

- **Municipal Power Authorities**: Secure rapid funding for emergency response and grid restoration
- **Utility Companies**: Hedge against revenue loss and customer compensation costs during weather events
- **Emergency Management**: Access immediate capital for disaster response operations
- **Infrastructure Operators**: Protect against financial impacts of severe weather disruptions

## Key Features

- **Parametric Triggers**: Automated payouts based on objective telemetry data
- **Real-Time Monitoring**: Oracle-fed data updates for outage duration and storm severity
- **Transparent Operations**: All contract logic and trigger conditions visible on-chain
- **Fast Settlement**: Immediate payout execution when conditions are met
- **No Claims Processing**: Elimination of traditional insurance claim delays

## Technical Architecture

### Oracle Integration

The system relies on trusted oracle feeds that provide:
- Feeder-level outage metrics (SAIDI: System Average Interruption Duration Index)
- SAIFI metrics (System Average Interruption Frequency Index)
- Real-time weather severity composites
- Lightning strike density and intensity
- Ice accretion measurements
- Wind speed data

### Smart Contract Interactions

Contracts operate independently without cross-contract calls, maintaining simplicity and reducing attack surface. Each contract manages its specific domain:
- Oracle contracts store and validate incoming telemetry data
- Payout contract reads threshold configurations and executes transfers

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity smart contract development tool
- [Stacks Blockchain](https://www.stacks.co/) - Layer-1 blockchain for Bitcoin
- Node.js and npm (for testing infrastructure)

### Installation

```bash
# Clone the repository
git clone https://github.com/idheisja-star/Grid-Outage-Index-Cover.git
cd Grid-Outage-Index-Cover

# Install dependencies
npm install

# Check contract syntax
clarinet check

# Run tests
npm test
```

### Contract Deployment

1. Configure network settings in `settings/Devnet.toml`, `settings/Testnet.toml`, or `settings/Mainnet.toml`
2. Deploy contracts using Clarinet console or deployment scripts
3. Initialize oracle feeds with authorized data providers
4. Configure payout thresholds and coverage caps

## Development

### Project Structure

```
Grid-Outage-Index-Cover/
├── contracts/
│   ├── outage-duration-oracle.clar
│   ├── storm-severity-oracle.clar
│   └── resilience-payouts.clar
├── tests/
│   └── [test files]
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
├── Clarinet.toml
├── package.json
└── README.md
```

### Testing

Run the full test suite:

```bash
clarinet test
```

### Code Quality

All contracts follow Clarity best practices:
- No cross-contract dependencies
- Explicit error handling
- Clear function naming conventions
- Comprehensive input validation

## Security Considerations

- **Oracle Trust**: System relies on trusted oracle data sources
- **Threshold Configuration**: Payout thresholds should be carefully calibrated
- **Authorization**: Only authorized addresses can update oracle data
- **Fund Management**: Adequate contract funding required for payout obligations

## Contributing

Contributions are welcome! Please ensure:
- All contracts pass `clarinet check`
- Test coverage for new functionality
- Clear documentation of changes
- Adherence to existing code style

## License

MIT License

## Contact

For questions or support, please open an issue on the GitHub repository.

## Acknowledgments

Built with Clarity on the Stacks blockchain, bringing parametric insurance to Bitcoin's ecosystem.
