cd ~/fabric-samples/production
export PATH="$HOME/fabric-samples/bin:$PATH"

./network.sh clean
./network.sh up -g couchdb
./network.sh createChannel
export PATH=../bin:$PATH
./network.sh deployCC -c didchannel -ccn basic -ccp ./chaincode/chaincode-go -ccl go

docker compose -f compose/docker-compose.yaml --env-file .env up -d --build blockchain-api
docker logs -f blockchain-api
